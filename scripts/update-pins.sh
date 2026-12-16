#!/usr/bin/env bash
#
# scripts/update-pins.sh — repo-wide URL-pin updater (see /tmp/pinspec/table.md
# for the full pin inventory this implements).
#
# Design constraints:
#
# * Version discovery NEVER uses the GitHub REST API — the shared egress IP is
#   API-rate-limited (proven 2026-12-07). Instead:
#     - release tags via plain `git ls-remote --tags --refs` + `sort -V`
#       (git protocol, no quota), or
#     - the releases/latest REDIRECT trick: `curl -sIL -w '%{url_effective}'
#       https://github.com/<o>/<r>/releases/latest` and take the tag off the
#       final URL. No API, no download.
#     - npm pins use registry metadata only (`dist-tags.latest` +
#       `versions[v].dist.integrity`); the integrity string IS the SRI hash
#       nix needs, so npm bumps are hash-free.
#     - HuggingFace LFS files expose their sha256 oid in the `x-linked-etag`
#       header of a HEAD /resolve request — free to read, but verifying a new
#       model hash would need a multi-GB download.
#
# * Version-bumped pins (GitHub release artifacts, git revs, npm deps, Go
#   vendorHash) deterministically prefetch their new hashes in apply mode
#   before writing any file; if prefetching fails, the pin is left unbumped so
#   `nh os switch --update` never hits a hash mismatch. Big HuggingFace model
#   files remain WARN-ONLY (never prefetched here).
#
# * NEVER touched, ever:
#     - modules/hosts/lenovo-legion-16iah7h-PF3XJ8SP/private/dev/agentics/
#       ninfer/default.nix rows 36/43/44 (pinned-commit artifacts) — the file
#       is owned by the ninfer module task; this script only READS it.
#     - sillytavern.nix container digest pin (out of scope).
#     - omp (packages/omp/release.nix): has its own updater, run first by
#       the nh wrapper.
#
# Semantics:
#   update-pins.sh                 apply version bumps (hash-bump pins warn)
#   update-pins.sh --dry           print would-be changes, write nothing
#   update-pins.sh --lint          same as --dry, but always exits 0 (CI)
#   update-pins.sh --only NAME...  restrict to pins by short name
#
# Every applied edit is verified with `nix-instantiate --parse` and REVERTED
# if the file stops parsing. Files are rewritten via in-place truncation
# (permissions preserved). Edits target a unique anchor (the current version/
# rev/hash string); a missing or ambiguous anchor is a `fail`, never a silent
# skip.

set -u
export LC_ALL=C
export GIT_TERMINAL_PROMPT=0
umask 022

REPO_ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
cd -- "$REPO_ROOT"

# ---------------------------------------------------------------------------
# output / state
# ---------------------------------------------------------------------------

MODE=apply
FAILED=0
N_OK=0 N_WARN=0 N_FAIL=0
ONLY=()
ONLYHIT=0
declare -A CACHE   # dedupe identical repo/registry lookups across pins
PARSED=()          # files already parse-checked this run

ok()   { printf 'ok %s\n'   "$1"; N_OK=$((N_OK + 1)); }
warn() { printf 'warn %s\n' "$1"; N_WARN=$((N_WARN + 1)); }
info() { printf 'info %s\n' "$1"; }
fail() { printf 'fail %s\n' "$*"; N_FAIL=$((N_FAIL + 1)); FAILED=1; }

usage() {
  sed -n '2,40p' "${BASH_SOURCE[0]}" | sed 's/^# \{0,1\}//'
}

while [ $# -gt 0 ]; do
  case $1 in
    --dry)  MODE=dry ;;
    --lint) MODE=lint ;;
    --only) ONLY+=("$2"); shift ;;
    --only=*) ONLY+=("${1#--only=}") ;;
    -h|--help) usage; exit 0 ;;
    *) printf 'unknown argument: %s\n' "$1" >&2; usage >&2; exit 2 ;;
  esac
  shift
done

# ---------------------------------------------------------------------------
# primitives
# ---------------------------------------------------------------------------

# All network: 10s connect, 30s total. git: timeout 30. Never fetch bodies of
# artifacts — metadata endpoints and redirects only.
http() { curl -sL --connect-timeout 10 --max-time 30 "$@"; }

parse_ok() { nix-instantiate --parse "$1" >/dev/null 2>&1; }

# run cmd, cache result (incl. failures) under key — identical repos across
# pins hit the network once.
cached() {
  local k=$1; shift
  if [ -z "${CACHE[$k]+x}" ]; then
    CACHE[$k]=$("$@" 2>/dev/null) || CACHE[$k]=""
  fi
  printf '%s' "${CACHE[$k]}"
  [ -n "${CACHE[$k]}" ]
}

# Latest stable release tag of owner/repo via the releases/latest redirect.
gh_latest_tag() {
  local u
  u=$(curl -sI -L -o /dev/null --connect-timeout 10 --max-time 30 \
        -w '%{url_effective}' "https://github.com/$1/releases/latest") || return 1
  u=${u##*/tag/}
  [[ $u != */* ]] || return 1          # no /tag/ segment -> no release found
  u=$(printf '%b' "${u//%/\\x}")       # decode %2B etc in tags
  # "latest" can point at a non-release tag (e.g. rpgmakermlinux's
  # appimagev1); require a version-looking tag so gh_max_tag can fall back.
  [[ $u =~ ^v?[0-9] ]] || return 1
  printf '%s' "$u"
}

# Highest semver tag matching filter (git protocol, no API quota).
gh_max_tag() { # owner/repo grep-ERE-filter
  timeout 30 git ls-remote --tags --refs "https://github.com/$1" 2>/dev/null \
    | awk -F/ '{print $NF}' | grep -E "^$2\$" | sort -V | tail -n1
}

gh_head_rev() { # owner/repo [ref]
  timeout 30 git ls-remote "https://github.com/$1" "${2:-HEAD}" 2>/dev/null \
    | awk 'NR == 1 {print $1}'
}

npm_url_pkg() { printf '%s' "${1/\//%2f}"; }   # @scope/name -> @scope%2fname

npm_latest() { # pkg -> dist-tags.latest
  local j
  j=$(http -H 'Accept: application/vnd.npm.install-v1+json' \
        "https://registry.npmjs.org/$(npm_url_pkg "$1")") || return 1
  jq -r '."dist-tags".latest // empty' <<<"$j"
}

npm_integrity() { # pkg version -> dist.integrity (SRI form)
  local j
  j=$(http -H 'Accept: application/vnd.npm.install-v1+json' \
        "https://registry.npmjs.org/$(npm_url_pkg "$1")/$2") || return 1
  jq -r '.dist.integrity // empty' <<<"$j"
}

hf_oid() { # hf /resolve path -> LFS sha256 oid (x-linked-etag / etag)
  local h et try
  for try in 1 2 3; do
    h=$(curl -sI --connect-timeout 10 --max-time 30 -H 'Accept-Encoding: identity' \
          "https://huggingface.co/$1") || { sleep 2; continue; }
    et=$(awk 'tolower($1) == "x-linked-etag:" {print $2; exit}' <<<"$h")
    [ -n "$et" ] || et=$(awk 'tolower($1) == "etag:" {print $2; exit}' <<<"$h")
    [ -n "$et" ] || { sleep 2; continue; }   # HF HEADs are intermittently
    # HTTP/1.1 responses carry CRLF line endings (HTTP/2 does not) — strip
    # CR, quotes and the W/ weak-validator prefix.
    et=${et%$'\r'}; et=${et#W/}; et=${et%\"}; et=${et#\"}
    printf '%s' "$et"
    return 0
  done
  return 1
}

# SRI base64 digest -> hex (for comparing pinned hashes to HF LFS oids).
sri_to_hex() {
  awk 'BEGIN {
    split("A B C D E F G H I J K L M N O P Q R S T U V W X Y Z a b c d e f g h i j k l m n o p q r s t u v w x y z 0 1 2 3 4 5 6 7 8 9 + /", t, " ")
    for (i = 1; i <= 64; i++) map[t[i]] = i - 1
  }
  {
    s = $0; sub(/^sha(256|512)-/, "", s); gsub(/[^A-Za-z0-9+\/]/, "", s)
    out = ""; acc = 0; nb = 0
    for (i = 1; i <= length(s); i++) {
      acc = acc * 64 + map[substr(s, i, 1)]; nb += 6
      while (nb >= 8) { nb -= 8; out = out sprintf("%02x", int(acc / 2^nb) % 256); acc = acc % 2^nb }
    }
    print out
  }' <<<"$1"
}

is_sri() { # well-formed sha256/sha512 SRI
  printf '%s' "$1" | grep -Eq '^sha256-[A-Za-z0-9+/]{43}=$|^sha512-[A-Za-z0-9+/]{86}==$'
}

prefetch_url_hash() { # url -> SRI sha256
  local out h
  out=$(nix store prefetch-file --json "$1" 2>/dev/null) || return 1
  h=$(jq -r '.hash // empty' <<<"$out")
  is_sri "$h" || return 1
  printf '%s' "$h"
}

prefetch_unpack_hash() { # url -> SRI sha256 (strips single top-level dir like fetchzip/fetchFromGitHub)
  local out h
  out=$(nix store prefetch-file --unpack --json "$1" 2>/dev/null) || return 1
  h=$(jq -r '.hash // empty' <<<"$out")
  is_sri "$h" || return 1
  printf '%s' "$h"
}

run_npm_cmd() {
  if command -v npm >/dev/null 2>&1; then
    npm "$@"
  else
    nix shell --inputs-from "$REPO_ROOT" nixpkgs#nodejs -c npm "$@"
  fi
}

prefetch_npm_deps_hash() { # package-lock.json -> SRI sha256
  local h
  if command -v prefetch-npm-deps >/dev/null 2>&1; then
    h=$(prefetch-npm-deps "$1" 2>/dev/null) || return 1
  else
    h=$(nix run --inputs-from "$REPO_ROOT" nixpkgs#prefetch-npm-deps -- "$1" 2>/dev/null) || return 1
  fi
  h=$(printf '%s' "$h" | tail -n1 | tr -d '\r')
  is_sri "$h" || return 1
  printf '%s' "$h"
}

prefetch_go_vendor_hash() { # owner repo rev src_hash mod_root -> SRI sha256
  local owner=$1 repo=$2 rev=$3 src_hash=$4 mod_root=$5
  local out h
  out=$(nix build --no-link --impure --expr "
    let
      flake = builtins.getFlake \"${REPO_ROOT}\";
      pkgs = flake.inputs.nixpkgs.legacyPackages.\${builtins.currentSystem};
    in (pkgs.buildGoModule {
      pname = \"${repo}-vendor\";
      version = \"0\";
      src = pkgs.fetchFromGitHub {
        owner = \"${owner}\";
        repo = \"${repo}\";
        rev = \"${rev}\";
        hash = \"${src_hash}\";
      };
      modRoot = \"${mod_root}\";
      vendorHash = pkgs.lib.fakeHash;
    }).goModules
  " 2>&1 || true)
  h=$(printf '%s\n' "$out" | sed -nE 's/.*got:[[:space:]]+(sha(256|512)-[A-Za-z0-9+/=]+).*/\1/p' | tail -n1)
  is_sri "$h" || return 1
  printf '%s' "$h"
}

# -1 if a < b, 0 if equal, 1 if a > b (semver-ish via sort -V; non-versions
# sort after numeric-looking strings, so garbage "newer" tags read as bumps
# only when they really sort above).
vercmp() {
  local a=$1 b=$2
  [ "$a" = "$b" ] && { printf 0; return; }
  if [ "$(printf '%s\n%s\n' "$a" "$b" | sort -V | head -n1)" = "$a" ]; then
    printf -- -1
  else
    printf 1
  fi
}

# ---------------------------------------------------------------------------
# file editing (CONTENT buffer + unique-anchor replacement)
# ---------------------------------------------------------------------------

NAME="" FILE="" CONTENT=""

begin() { # name file — load file, parse-check once per file per run
  NAME=$1 FILE=$2
  CONTENT=$(cat -- "$FILE") || { fail "$NAME" "cannot read $FILE"; return 1; }
  local f
  for f in "${PARSED[@]}"; do [ "$f" = "$FILE" ] && return 0; done
  PARSED+=("$FILE")
  if ! parse_ok "$FILE"; then
    fail "$NAME" "$FILE does not parse (nix-instantiate --parse)"
    return 1
  fi
}

# Replace the FIRST occurrence of a literal anchor; anything other than
# exactly one occurrence is anchor drift -> fail (never a silent skip).
rep() {
  local n
  n=$(printf '%s' "$CONTENT" | grep -oF -- "$1" | wc -l)
  if [ "$n" -ne 1 ]; then
    fail "$NAME" "anchor '$1' found $n times in $FILE (expected exactly 1)"
    return 1
  fi
  CONTENT=${CONTENT/"$1"/"$2"}
}

# Like rep but silent no-op when the anchor is absent (optional doc lines).
rep_opt() {
  local n
  n=$(printf '%s' "$CONTENT" | grep -oF -- "$1" | wc -l)
  [ "$n" -eq 1 ] || return 0
  CONTENT=${CONTENT/"$1"/"$2"}
}

# Bump a `var = "..."` binding; the pinned old value is itself the anchor.
bump_var() { # var old new
  local pv=""
  case $2 in v*) pv=v ;; esac
  local nv=$3
  case $nv in v*) nv=${nv#v} ;; esac
  rep "$1 = \"$2\"" "$1 = \"$pv$nv\""
}

# First `hash = "sha<kind>-..."` attr in the current content.
first_hash_attr() {
  printf '%s' "$CONTENT" \
    | grep -oE 'hash = "sha(256|512)-[^"]*"' | head -n1 \
    | sed -E 's/^hash = "//; s/"$//'
}

# The hash attr within 2 lines after an anchor (URL / pkgName binding).
hash_after() {
  printf '%s' "$CONTENT" | grep -A2 -F -- "$1" \
    | grep -oE 'hash = "sha(256|512)-[^"]*"' | head -n1 \
    | sed -E 's/^hash = "//; s/"$//'
}

# Current value of a `VAR = "..."` binding: exactly one match required,
# anything else is anchor drift. Pins are read from the file (not hardcoded)
# so the script stays idempotent after its own bumps.
var_binding() { # var -> value (uses $CONTENT)
  local n v
  n=$(printf '%s' "$CONTENT" | grep -cE "(^|[^a-zA-Z])$1 = \"")
  [ "$n" -eq 1 ] || return 1
  v=$(printf '%s' "$CONTENT" | grep -oE "(^|[^a-zA-Z])$1 = \"[^\"]*\"" | head -n1)
  v=${v#*\"}; v=${v%\"}
  [ -n "$v" ] || return 1
  printf '%s' "$v"
}

# Value of the `VAR = "..."` binding on the line AFTER an anchor line
# (disambiguates files with several same-named bindings).
var_binding_after() { # anchor var -> value (uses $CONTENT)
  local n v
  n=$(printf '%s' "$CONTENT" | grep -A1 -F -- "$1" | grep -cE "(^|[^a-zA-Z])$2 = \"")
  [ "$n" -eq 1 ] || return 1
  v=$(printf '%s' "$CONTENT" | grep -A1 -F -- "$1" \
        | grep -oE "(^|[^a-zA-Z])$2 = \"[^\"]*\"" | head -n1)
  v=${v#*\"}; v=${v%\"}
  [ -n "$v" ] || return 1
  printf '%s' "$v"
}

# Version embedded literally in a URL: segment between PREFIX and SUFFIX.
url_version() { # prefix suffix -> version (uses $CONTENT)
  local n seg
  n=$(printf '%s' "$CONTENT" | grep -cF -- "$1")
  [ "$n" -eq 1 ] || return 1
  seg=${CONTENT#*"$1"}
  seg=${seg%%"$2"*}
  [ -n "$seg" ] && [ "$seg" != "$CONTENT" ] || return 1
  printf '%s' "$seg"
}

# Write CONTENT back: in-place truncation keeps permissions; parse-verify and
# revert on failure. No-op in --dry/--lint.
apply_file() { # file content
  [ "$MODE" = apply ] || return 0
  local tmp
  tmp=$(mktemp) || { fail "$NAME" "mktemp failed"; return 1; }
  cat -- "$1" >"$tmp"
  printf '%s' "$2" >"$1"
  if ! parse_ok "$1"; then
    cat -- "$tmp" >"$1"
    rm -f -- "$tmp"
    fail "$NAME" "post-edit parse failed, reverted"
    return 1
  fi
  rm -f -- "$tmp"
  return 0
}

# ---------------------------------------------------------------------------
# drivers
# ---------------------------------------------------------------------------

# GitHub release pin: bump version binding and prefetch the release artifact
# hash atomically in apply mode (pass --unpack as $1 for fetchzip).
drv_ghver() { # [--unpack] name file var owner/repo [extrawarn]
  local unpack=0
  if [ "$1" = --unpack ]; then unpack=1; shift; fi
  local name=$1 file=$2 var=$3 repo=$4 extra=${5:-}
  begin "$name" "$file" || return 0
  local latest old
  # The pin's URL template as written in the file (first fetchurl/fetchzip URL
  # on the version binding's fetch block): used by the asset-rename probe and
  # hash prefetch below.
  local URL_TEMPLATE
  URL_TEMPLATE=$(printf '%s' "$CONTENT" | sed -nE 's/^[[:space:]]*url[[:space:]]*=[[:space:]]*"(https:\/\/github\.com\/[^"]+)".*/\1/p' | head -n1)
  latest=$(cached "ghtag:$repo" gh_latest_tag "$repo") \
    || latest=$(cached "ghtags:$repo" gh_max_tag "$repo" 'v?[0-9].*') \
    || { warn "$name: could not determine latest GitHub release (unreachable?)"; return 0; }
  old=$(var_binding "$var") \
    || { fail "$name: '$var' binding not found/unambiguous in $FILE"; return 0; }
  local newv=${latest#v} oldv=${old#v}
  if [ "$newv" = "$oldv" ]; then
    ok "$name: up-to-date (v$newv)"
    return 0
  fi
  case "$(vercmp "$oldv" "$newv")" in
    1) warn "$name: upstream latest v$newv sorts below pinned v$oldv; not bumping"; return 0 ;;
  esac
  local probe_url=""
  if [ -n "${URL_TEMPLATE:-}" ]; then
    probe_url=$(sed -E 's|\$\{[a-zA-Z_][a-zA-Z0-9_.]*\}|'"${newv//|/\\|}"'|g' <<<"$URL_TEMPLATE")
    local code
    code=$(curl -s -o /dev/null -I -L --connect-timeout 10 --max-time 30 \
      -w '%{http_code}' -- "$probe_url") || code=000
    if [ "$code" != 200 ] && [ "$code" != 302 ]; then
      fail "$name: asset for v$newv not at pinned URL template (HTTP $code); \
rewrite the URL by hand (asset renamed upstream)"
      return 0
    fi
  fi
  if [ "$MODE" = apply ]; then
    [ -n "$probe_url" ] || { fail "$name: no URL template found for hash prefetch"; return 0; }
    local oldh newh
    oldh=$(first_hash_attr)
    [ -n "$oldh" ] || { fail "$name: no hash attr found in $FILE"; return 0; }
    if [ "$unpack" -eq 1 ]; then
      newh=$(prefetch_unpack_hash "$probe_url") || { warn "$name: failed to prefetch unpacked hash for v$newv; leaving at v$oldv"; return 0; }
    else
      newh=$(prefetch_url_hash "$probe_url") || { warn "$name: failed to prefetch hash for v$newv; leaving at v$oldv"; return 0; }
    fi
    rep "hash = \"$oldh\"" "hash = \"$newh\"" || return 0
  fi
  bump_var "$var" "$old" "$latest" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "$name: bumped v$oldv -> v$newv"
  if [ -n "$extra" ]; then warn "$name: $extra"; fi
  return 0
}

# fetchFromGitHub/fetchzip main-HEAD rev pin: bump rev and prefetch unpacked
# NAR hash atomically in apply mode.
drv_ghrev() { # name file owner/repo [ref]
  local name=$1 file=$2 repo=$3 ref=${4:-HEAD}
  begin "$name" "$file" || return 0
  local rev old
  rev=$(cached "ghrev:$repo:$ref" gh_head_rev "$repo" "$ref")
  if [ -z "$rev" ] || ! [[ $rev =~ ^[0-9a-f]{40}$ ]]; then
    warn "$name: could not read $ref rev of $repo (git ls-remote failed)"
    return 0
  fi
  old=$(var_binding rev) \
    || { fail "$name: 'rev' binding not found/unambiguous in $FILE"; return 0; }
  if [ "$rev" = "$old" ]; then
    ok "$name: up-to-date (${rev:0:7})"
    return 0
  fi
  if [ "$MODE" = apply ]; then
    local oldh newh url
    oldh=$(first_hash_attr)
    [ -n "$oldh" ] || { fail "$name: no hash attr found in $FILE"; return 0; }
    url="https://github.com/$repo/archive/${rev}.tar.gz"
    newh=$(prefetch_unpack_hash "$url") \
      || { warn "$name: failed to prefetch unpacked hash for ${rev:0:7}; leaving at ${old:0:7}"; return 0; }
    rep "hash = \"$oldh\"" "hash = \"$newh\"" || return 0
  fi
  bump_var rev "$old" "$rev" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "$name: bumped rev ${old:0:7} -> ${rev:0:7}"
  return 0
}

# HuggingFace /resolve/main pin: HEAD metadata only; big artifact -> warn-only
# never edited here.
drv_hf() { # name file url_anchor
  local name=$1 file=$2 anchor=$3
  begin "$name" "$file" || return 0
  printf '%s' "$CONTENT" | grep -qF -- "$anchor" \
    || { fail "$name" "URL anchor not found in $FILE"; return 0; }
  local old oid hex
  # the SRI hash attr on the line after the URL is the pinned LFS oid
  old=$(hash_after "$anchor")
  if ! is_sri "$old"; then
    fail "$name" "no SRI hash attr found after the pinned URL in $FILE"
    return 0
  fi
  oid=$(cached "hf:$anchor" hf_oid "$anchor")
  if ! [[ $oid =~ ^[0-9a-f]{64}$ ]]; then
    warn "$name: could not read HF LFS oid (HEAD metadata unavailable); manual re-pin required"
    return 0
  fi
  hex=$(sri_to_hex "$old")
  if [ "$oid" = "$hex" ]; then
    ok "$name: up-to-date (LFS oid matches pin)"
  else
    warn "$name: upstream artifact changed (LFS oid $oid); manual re-pin required"
  fi
  return 0
}

# ---------------------------------------------------------------------------
# pins — modules/features
# ---------------------------------------------------------------------------

MF=modules/features
MD=modules/hosts/dell-latitude-E7270-H836QF2/private
ML=modules/hosts/lenovo-legion-16iah7h-PF3XJ8SP/private
NINFER=$ML/dev/agentics/ninfer/default.nix   # READ-ONLY for this script

pin_gnirehtet()      { drv_ghver --unpack gnirehtet $MF/apps/gnirehtet.nix version Genymobile/gnirehtet; }
pin_openidea()       { drv_ghver openidea       $MF/apps/editors/openidea.nix version l0ng-ai/openidea; }
pin_tfm-tui()        { drv_ghver tfm-tui        $MF/apps/file-managers/tfm.nix version clarkarch/tfm-tui; }
pin_romi()           { drv_ghver romi           $MF/apps/gaming/romi.nix version TitaniteScale/romi; }
pin_rpgmaker-linux() { drv_ghver rpgmaker-linux $MF/apps/gaming/rpgmakermlinux-cicpoffs.nix version bakustarver/rpgmakermlinux-cicpoffs; }
pin_wlib()           { drv_ghver wlib           $MF/apps/gaming/wlib.nix version kirin-3/wLib; }
pin_risuai()         { drv_ghver risuai         $MF/apps/gaming/roleplaying/risuai.nix version kwaroran/RisuAI; }
pin_lark-cli() {
  local file=$MF/apps/messaging/lark-cli.nix repo=larksuite/cli
  begin lark-cli "$file" || return 0
  local latest old
  latest=$(cached "ghtag:$repo" gh_latest_tag "$repo") \
    || latest=$(cached "ghtags:$repo" gh_max_tag "$repo" 'v?[0-9].*') \
    || { warn "lark-cli: could not determine latest GitHub release (unreachable?)"; return 0; }
  old=$(var_binding larkVersion) \
    || { fail "lark-cli: 'larkVersion' binding not found/unambiguous in $FILE"; return 0; }
  local newv=${latest#v} oldv=${old#v}
  if [ "$newv" = "$oldv" ]; then ok "lark-cli: up-to-date (v$newv)"; return 0; fi
  case "$(vercmp "$oldv" "$newv")" in
    1) warn "lark-cli: upstream latest v$newv sorts below pinned v$oldv; not bumping"; return 0 ;;
  esac
  if [ "$MODE" = apply ]; then
    local url_amd64 url_arm64 old_amd64 old_arm64 new_amd64 new_arm64
    url_amd64="https://github.com/larksuite/cli/releases/download/v${newv}/lark-cli-${newv}-linux-amd64.tar.gz"
    url_arm64="https://github.com/larksuite/cli/releases/download/v${newv}/lark-cli-${newv}-linux-arm64.tar.gz"
    old_amd64=$(var_binding amd64) || { fail "lark-cli: 'amd64' hash not found in $FILE"; return 0; }
    old_arm64=$(var_binding arm64) || { fail "lark-cli: 'arm64' hash not found in $FILE"; return 0; }
    new_amd64=$(prefetch_url_hash "$url_amd64") || { warn "lark-cli: failed to prefetch amd64 hash for v$newv; leaving at v$oldv"; return 0; }
    new_arm64=$(prefetch_url_hash "$url_arm64") || { warn "lark-cli: failed to prefetch arm64 hash for v$newv; leaving at v$oldv"; return 0; }
    rep "amd64 = \"$old_amd64\"" "amd64 = \"$new_amd64\"" || return 0
    rep "arm64 = \"$old_arm64\"" "arm64 = \"$new_arm64\"" || return 0
  fi
  bump_var larkVersion "$old" "$latest" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "lark-cli: bumped v$oldv -> v$newv"
  return 0
}
pin_zalo()           { info "zalo: flake input github:VN-Linux-Family/zalo-for-linux; version pinned upstream (nix/sources.json) — bump via nix flake update --update-input zalo-for-linux"; }
pin_deckcraft()      { drv_ghver deckcraft      $MF/apps/office/deckcraft.nix version storytold/deckcraft; }
pin_gridcraft()      { drv_ghver gridcraft      $MF/apps/office/gridcraft.nix version storytold/gridcraft; }
pin_wordcraft()      { drv_ghver wordcraft      $MF/apps/office/wordcraft.nix version storytold/wordcraft; }
pin_tabularis()      { drv_ghver tabularis      $MF/apps/sql/tabularis.nix version TabularisDB/tabularis; }
pin_world-monitor() {
  local file=$MF/apps/world-monitor.nix repo=koala73/worldmonitor
  begin world-monitor "$file" || return 0
  local latest old
  latest=$(cached "ghtag:$repo" gh_latest_tag "$repo") \
    || latest=$(cached "ghtags:$repo" gh_max_tag "$repo" 'v?[0-9].*') \
    || { warn "world-monitor: could not determine latest GitHub release (unreachable?)"; return 0; }
  old=$(var_binding version) \
    || { fail "world-monitor: 'version' binding not found/unambiguous in $FILE"; return 0; }
  local newv=${latest#v} oldv=${old#v}
  if [ "$newv" = "$oldv" ]; then ok "world-monitor: up-to-date (v$newv)"; return 0; fi
  case "$(vercmp "$oldv" "$newv")" in
    1) warn "world-monitor: upstream latest v$newv sorts below pinned v$oldv; not bumping"; return 0 ;;
  esac
  if [ "$MODE" = apply ]; then
    local url_amd64 url_arm64 old_amd64 old_arm64 new_amd64 new_arm64
    url_amd64="https://github.com/koala73/worldmonitor/releases/download/v${newv}/World.Monitor_${newv}_amd64.AppImage"
    url_arm64="https://github.com/koala73/worldmonitor/releases/download/v${newv}/World.Monitor_${newv}_aarch64.AppImage"
    old_amd64=$(hash_after 'arch = "amd64"') || true
    old_arm64=$(hash_after 'arch = "aarch64"') || true
    [ -n "$old_amd64" ] && [ -n "$old_arm64" ] || { fail "world-monitor: arch hashes not found in $FILE"; return 0; }
    new_amd64=$(prefetch_url_hash "$url_amd64") || { warn "world-monitor: failed to prefetch amd64 hash for v$newv; leaving at v$oldv"; return 0; }
    new_arm64=$(prefetch_url_hash "$url_arm64") || { warn "world-monitor: failed to prefetch aarch64 hash for v$newv; leaving at v$oldv"; return 0; }
    rep "hash = \"$old_amd64\"" "hash = \"$new_amd64\"" || return 0
    rep "hash = \"$old_arm64\"" "hash = \"$new_arm64\"" || return 0
  fi
  bump_var version "$old" "$latest" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "world-monitor: bumped v$oldv -> v$newv"
  return 0
}
pin_cli-proxy-api()  { drv_ghver cli-proxy-api  $MF/dev/agentics/cliproxyapi.nix version router-for-me/CLIProxyAPI; }
pin_learnharness()   { drv_ghver learnharness   $MF/dev/agentics/harnesses/learnharness.nix version amosblomqvist/learnharness; }

pin_openrig() {
  local file=$MF/apps/openrig.nix lockfile=$MF/apps/openrig-lock.json repo=mvschwarz/openrig
  begin openrig "$file" || return 0
  local latest old
  latest=$(cached "ghtag:$repo" gh_latest_tag "$repo") \
    || latest=$(cached "ghtags:$repo" gh_max_tag "$repo" 'v?[0-9].*') \
    || { warn "openrig: could not determine latest GitHub release (unreachable?)"; return 0; }
  old=$(var_binding version) \
    || { fail "openrig: 'version' binding not found/unambiguous in $FILE"; return 0; }
  local newv=${latest#v} oldv=${old#v}
  if [ "$newv" = "$oldv" ]; then ok "openrig: up-to-date (v$newv)"; return 0; fi
  case "$(vercmp "$oldv" "$newv")" in
    1) warn "openrig: upstream latest v$newv sorts below pinned v$oldv; not bumping"; return 0 ;;
  esac
  if [ "$MODE" = apply ]; then
    local url pf_json new_src old_src old_npm new_npm store_path tmp
    url="https://codeload.github.com/mvschwarz/openrig/tar.gz/refs/tags/v${newv}"
    old_src=$(var_binding srcHash) || { fail "openrig: 'srcHash' binding not found in $FILE"; return 0; }
    old_npm=$(var_binding npmDepsHash) || { fail "openrig: 'npmDepsHash' binding not found in $FILE"; return 0; }
    pf_json=$(nix store prefetch-file --unpack --json "$url" 2>/dev/null) \
      || { warn "openrig: failed to prefetch source for v$newv; leaving at v$oldv"; return 0; }
    new_src=$(jq -r '.hash // empty' <<<"$pf_json")
    store_path=$(jq -r '.storePath // empty' <<<"$pf_json")
    if ! is_sri "$new_src" || [ ! -d "$store_path" ]; then
      warn "openrig: invalid prefetch output for v$newv; leaving at v$oldv"
      return 0
    fi
    tmp=$(mktemp -d) || { fail "openrig: mktemp failed"; return 0; }
    cp -r "$store_path/." "$tmp/" && chmod -R u+w "$tmp"
    if ! (cd "$tmp" && run_npm_cmd install --package-lock-only --ignore-scripts >/dev/null 2>&1) || [ ! -f "$tmp/package-lock.json" ]; then
      rm -rf -- "$tmp"
      warn "openrig: failed to regenerate package-lock.json for v$newv; leaving at v$oldv"
      return 0
    fi
    if ! new_npm=$(prefetch_npm_deps_hash "$tmp/package-lock.json"); then
      rm -rf -- "$tmp"
      warn "openrig: failed to compute npmDepsHash for v$newv; leaving at v$oldv"
      return 0
    fi
    cp "$tmp/package-lock.json" "$lockfile"
    rm -rf -- "$tmp"
    rep "srcHash = \"$old_src\"" "srcHash = \"$new_src\"" || return 0
    rep "npmDepsHash = \"$old_npm\"" "npmDepsHash = \"$new_npm\"" || return 0
  fi
  bump_var version "$old" "$latest" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "openrig: bumped v$oldv -> v$newv"
  return 0
}

# rpgmaker mkxp-z payload: mutable `libraries` tag, no version binding, hash
# inline — nothing to bump; only report whether the upstream asset moved.
pin_rpgmaker-mkxpz() {
  local file=$MF/apps/gaming/rpgmakermlinux-cicpoffs.nix
  local url="https://github.com/bakustarver/rpgmakermlinux-cicpoffs/releases/download/libraries/mkxp-z.x86_64.zip"
  begin rpgmaker-mkxpz "$file" || return 0
  printf '%s' "$CONTENT" | grep -qF "$url" \
    || { fail rpgmaker-mkxpz "libraries-tag URL anchor not found in $FILE"; return 0; }
  local code
  code=$(curl -sI -L -o /dev/null --connect-timeout 10 --max-time 30 \
           -w '%{http_code}' "$url") || code=000
  if [ "$code" = 200 ] || [ "$code" = 302 ]; then
    ok "rpgmaker-mkxpz: mutable 'libraries' tag, asset reachable (HTTP $code)"
  else
    warn "rpgmaker-mkxpz: mutable 'libraries'-tag asset returned HTTP $code; pin may be stale, manual re-hash required"
  fi
  return 0
}

# ---------------------------------------------------------------------------
# pins — npm
# ---------------------------------------------------------------------------

pin_disco() {
  local file=$MF/dev/agentics/harnesses/disco.nix pkg=@arex-skill/disco
  begin disco "$file" || return 0
  local latest int oldh cur
  latest=$(cached "npmlat:$pkg" npm_latest "$pkg") \
    || { warn "disco: npm registry unreachable"; return 0; }
  cur=$(var_binding discoVersion) \
    || { fail "disco: 'discoVersion' binding not found/unambiguous in $FILE"; return 0; }
  if [ "$latest" = "$cur" ]; then ok "disco: up-to-date (v$cur)"; return 0; fi
  case "$(vercmp "$cur" "$latest")" in
    1) warn "disco: latest v$latest sorts below pinned v$cur; not bumping"; return 0 ;;
  esac
  int=$(cached "npmint:$pkg:$latest" npm_integrity "$pkg" "$latest")
  is_sri "$int" || { fail disco "registry integrity malformed: '$int'"; return 0; }
  oldh=$(first_hash_attr)
  [ -n "$oldh" ] || { fail disco "no hash attr found in $FILE"; return 0; }
  if [ "$MODE" = apply ]; then
    local old_npm new_npm tmp tgz_url
    old_npm=$(var_binding npmDepsHash) || { fail disco "'npmDepsHash' binding not found in $FILE"; return 0; }
    tgz_url="https://registry.npmjs.org/@arex-skill/disco/-/disco-${latest}.tgz"
    tmp=$(mktemp -d) || { fail disco "mktemp failed"; return 0; }
    if ! http "$tgz_url" -o "$tmp/pkg.tgz" || ! tar -xzf "$tmp/pkg.tgz" -C "$tmp"; then
      rm -rf -- "$tmp"
      warn "disco: failed to fetch/unpack tarball for v$latest; leaving at v$cur"
      return 0
    fi
    if [ ! -f "$tmp/package/package-lock.json" ]; then
      if ! (cd "$tmp/package" && run_npm_cmd install --package-lock-only --ignore-scripts >/dev/null 2>&1) || [ ! -f "$tmp/package/package-lock.json" ]; then
        rm -rf -- "$tmp"
        warn "disco: failed to generate package-lock.json for v$latest; leaving at v$cur"
        return 0
      fi
    fi
    if ! new_npm=$(prefetch_npm_deps_hash "$tmp/package/package-lock.json"); then
      rm -rf -- "$tmp"
      warn "disco: failed to compute npmDepsHash for v$latest; leaving at v$cur"
      return 0
    fi
    rm -rf -- "$tmp"
    rep "npmDepsHash = \"$old_npm\"" "npmDepsHash = \"$new_npm\"" || return 0
  fi
  bump_var discoVersion "$cur" "$latest" || return 0
  rep "hash = \"$oldh\"" "hash = \"$int\"" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "disco: bumped v$cur -> v$latest"
  return 0
}

pin_codev-code() {
  local file=$MF/dev/agentics/harnesses/codev/default.nix
  local pkgs=(codev-code-linux-x64 codev-code-linux-arm64 codev-code-darwin-arm64 codev-code-darwin-x64)
  begin codev-code "$file" || return 0
  local p latest first="" int oldh cur
  cur=$(var_binding codevVersion) \
    || { fail "codev-code: 'codevVersion' binding not found/unambiguous in $FILE"; return 0; }
  for p in "${pkgs[@]}"; do
    latest=$(cached "npmlat:$p" npm_latest "$p") \
      || { warn "codev-code: npm registry unreachable for $p"; return 0; }
    if [ -z "$first" ]; then first=$latest; fi
    if [ "$latest" != "$first" ]; then
      fail codev-code "platform packages diverged ($p at $latest, expected $first)"
      return 0
    fi
  done
  latest=$first
  if [ "$latest" = "$cur" ]; then ok "codev-code: up-to-date (v$cur)"; return 0; fi
  case "$(vercmp "$cur" "$latest")" in
    1) warn "codev-code: latest v$latest sorts below pinned v$cur; not bumping"; return 0 ;;
  esac
  for p in "${pkgs[@]}"; do
    int=$(cached "npmint:$p:$latest" npm_integrity "$p" "$latest")
    is_sri "$int" || { fail codev-code "$p integrity malformed: '$int'"; return 0; }
    oldh=$(hash_after "pkgName = \"$p\"")
    [ -n "$oldh" ] || { fail codev-code "no hash attr found for $p in $FILE"; return 0; }
    rep "hash = \"$oldh\"" "hash = \"$int\"" || return 0
  done
  bump_var codevVersion "$cur" "$latest" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "codev-code: bumped v$cur -> v$latest (4 platform hashes)"
  return 0
}

pin_codev-ai() {
  local file=$MF/dev/agentics/harnesses/codev/default.nix pkg=codev-ai
  begin codev-ai "$file" || return 0
  local latest int oldh cur
  latest=$(cached "npmlat:$pkg" npm_latest "$pkg") \
    || { warn "codev-ai: npm registry unreachable"; return 0; }
  cur=$(var_binding version) \
    || { fail "codev-ai: 'version' binding not found/unambiguous in $FILE"; return 0; }
  if [ "$latest" = "$cur" ]; then ok "codev-ai: up-to-date (v$cur)"; return 0; fi
  case "$(vercmp "$cur" "$latest")" in
    1) warn "codev-ai: latest v$latest sorts below pinned v$cur; not bumping"; return 0 ;;
  esac
  int=$(cached "npmint:$pkg:$latest" npm_integrity "$pkg" "$latest")
  is_sri "$int" || { fail codev-ai "registry integrity malformed: '$int'"; return 0; }
  oldh=$(hash_after 'url = "https://registry.npmjs.org/codev-ai/-/codev-ai-${version}.tgz"')
  [ -n "$oldh" ] || { fail codev-ai "no hash attr found after codev-ai-$cur.tgz URL"; return 0; }
  if [ "$MODE" = apply ]; then
    local old_npm new_npm tmp tgz_url lockfile=$MF/dev/agentics/harnesses/codev/package-lock.json
    old_npm=$(var_binding npmDepsHash) || { fail codev-ai "'npmDepsHash' binding not found in $FILE"; return 0; }
    tgz_url="https://registry.npmjs.org/codev-ai/-/codev-ai-${latest}.tgz"
    tmp=$(mktemp -d) || { fail codev-ai "mktemp failed"; return 0; }
    if ! http "$tgz_url" -o "$tmp/pkg.tgz" || ! tar -xzf "$tmp/pkg.tgz" -C "$tmp"; then
      rm -rf -- "$tmp"
      warn "codev-ai: failed to fetch/unpack tarball for v$latest; leaving at v$cur"
      return 0
    fi
    if ! (cd "$tmp/package" && run_npm_cmd install --package-lock-only --ignore-scripts >/dev/null 2>&1) || [ ! -f "$tmp/package/package-lock.json" ]; then
      rm -rf -- "$tmp"
      warn "codev-ai: failed to generate package-lock.json for v$latest; leaving at v$cur"
      return 0
    fi
    sed 's#https://registry.npmjs.org/#https://registry.npmmirror.com/#g' "$tmp/package/package-lock.json" > "$tmp/mirror-lock.json"
    if ! new_npm=$(prefetch_npm_deps_hash "$tmp/mirror-lock.json"); then
      rm -rf -- "$tmp"
      warn "codev-ai: failed to compute npmDepsHash for v$latest; leaving at v$cur"
      return 0
    fi
    cp "$tmp/package/package-lock.json" "$lockfile"
    rm -rf -- "$tmp"
    rep "npmDepsHash = \"$old_npm\"" "npmDepsHash = \"$new_npm\"" || return 0
  fi
  bump_var version "$cur" "$latest" || return 0
  rep "hash = \"$oldh\"" "hash = \"$int\"" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "codev-ai: bumped v$cur -> v$latest"
  return 0
}

# pi-reasonix is pinned in ONE file (packages/omp/pi-reasonix.nix); the
# shared aspect and both host harnesses import it, so one bump reaches
# every consumer.
pin_pi-reasonix() {
  local file=packages/omp/pi-reasonix.nix
  local pkg=pi-reasonix
  begin pi-reasonix "$file" || return 0
  local latest int cur oldhash
  latest=$(cached "npmlat:$pkg" npm_latest "$pkg") \
    || { warn "pi-reasonix: npm registry unreachable"; return 0; }
  cur=$(var_binding version) \
    || { fail "pi-reasonix: 'version' binding not found/unambiguous in $FILE"; return 0; }
  if [ "$latest" = "$cur" ]; then ok "pi-reasonix: up-to-date (v$cur)"; return 0; fi
  case "$(vercmp "$cur" "$latest")" in
    1) warn "pi-reasonix: latest v$latest sorts below pinned v$cur; not bumping"; return 0 ;;
  esac
  int=$(cached "npmint:$pkg:$latest" npm_integrity "$pkg" "$latest")
  is_sri "$int" || { fail pi-reasonix "registry integrity malformed: '$int'"; return 0; }
  oldhash=$(first_hash_attr)
  [ -n "$oldhash" ] || { fail pi-reasonix "no sha512 hash attr found in $FILE"; return 0; }
  bump_var version "$cur" "$latest" || return 0
  rep "hash = \"$oldhash\"" "hash = \"$int\"" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "pi-reasonix: bumped v$cur -> v$latest"
  return 0
}

pin_omp-antigravity-acp-provider() {
  local file=$MF/dev/agentics/harnesses/omp/antigravity-acp-plugin.nix
  local pkg=omp-antigravity-acp-provider
  begin omp-antigravity-acp-provider "$file" || return 0
  local latest int oldh cur
  latest=$(cached "npmlat:$pkg" npm_latest "$pkg") \
    || { warn "omp-antigravity-acp-provider: npm registry unreachable"; return 0; }
  cur=$(var_binding pluginVersion) \
    || { fail "omp-antigravity-acp-provider: 'pluginVersion' binding not found/unambiguous in $FILE"; return 0; }
  if [ "$latest" = "$cur" ]; then ok "omp-antigravity-acp-provider: up-to-date (v$cur)"; return 0; fi
  case "$(vercmp "$cur" "$latest")" in
    1) warn "omp-antigravity-acp-provider: latest v$latest sorts below pinned v$cur; not bumping"; return 0 ;;
  esac
  int=$(cached "npmint:$pkg:$latest" npm_integrity "$pkg" "$latest")
  is_sri "$int" || { fail omp-antigravity-acp-provider "registry integrity malformed: '$int'"; return 0; }
  oldh=$(first_hash_attr)
  [ -n "$oldh" ] || { fail omp-antigravity-acp-provider "no hash attr found in $FILE"; return 0; }
  bump_var pluginVersion "$cur" "$latest" || return 0
  rep "hash = \"$oldh\"" "hash = \"$int\"" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "omp-antigravity-acp-provider: bumped v$cur -> v$latest (plugins package.json/lock derive from pluginVersion)"
  return 0
}

# ---------------------------------------------------------------------------
# pins — git revs and mixed
# ---------------------------------------------------------------------------

pin_rp()        { drv_ghrev rp          $MF/apps/gaming/roleplaying/rp.nix pnotisdev/rp; }
pin_lemonhunt() {
  local file=$MF/apps/lemonhunt/default.nix repo=thebanri/limoni
  begin lemonhunt "$file" || return 0
  local rev old
  rev=$(cached "ghrev:$repo:HEAD" gh_head_rev "$repo" HEAD)
  if [ -z "$rev" ] || ! [[ $rev =~ ^[0-9a-f]{40}$ ]]; then
    warn "lemonhunt: could not read HEAD rev of $repo (git ls-remote failed)"
    return 0
  fi
  old=$(var_binding rev) || { fail "lemonhunt: 'rev' binding not found/unambiguous in $FILE"; return 0; }
  if [ "$rev" = "$old" ]; then ok "lemonhunt: up-to-date (${rev:0:7})"; return 0; fi
  if [ "$MODE" = apply ]; then
    local oldh newh old_vh new_vh url
    oldh=$(first_hash_attr) || true
    [ -n "$oldh" ] || { fail "lemonhunt: no hash attr found in $FILE"; return 0; }
    old_vh=$(var_binding vendorHash) || { fail "lemonhunt: 'vendorHash' binding not found in $FILE"; return 0; }
    url="https://github.com/$repo/archive/${rev}.tar.gz"
    newh=$(prefetch_unpack_hash "$url") \
      || { warn "lemonhunt: failed to prefetch unpacked hash for ${rev:0:7}; leaving at ${old:0:7}"; return 0; }
    new_vh=$(prefetch_go_vendor_hash thebanri limoni "$rev" "$newh" "apps/lemonhunt") \
      || { warn "lemonhunt: failed to compute vendorHash for ${rev:0:7}; leaving at ${old:0:7}"; return 0; }
    rep "hash = \"$oldh\"" "hash = \"$newh\"" || return 0
    rep "vendorHash = \"$old_vh\"" "vendorHash = \"$new_vh\"" || return 0
  fi
  bump_var rev "$old" "$rev" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "lemonhunt: bumped rev ${old:0:7} -> ${rev:0:7}"
  return 0
}

pin_gpu-unlock() { drv_ghrev gpu-unlock $ML/firmware/gpu-unlock.nix Zagitta/gpu-unlock; }

# gods-eye-view: rev IS the release tag string (fetchFromGitHub).
pin_gods-eye-view() {
  local file=$MF/apps/gods-eye-view/default.nix repo=bilawalsidhu/gods-eye-view
  begin gods-eye-view "$file" || return 0
  local latest old
  latest=$(cached "ghtag:$repo" gh_latest_tag "$repo") \
    || latest=$(cached "ghtags:$repo" gh_max_tag "$repo" 'v?[0-9].*') \
    || { warn "gods-eye-view: could not determine latest GitHub release (unreachable?)"; return 0; }
  old=$(var_binding rev) || { fail "gods-eye-view: 'rev' binding not found/unambiguous in $FILE"; return 0; }
  local newv=${latest#v} oldv=${old#v}
  if [ "$newv" = "$oldv" ]; then ok "gods-eye-view: up-to-date (v$newv)"; return 0; fi
  case "$(vercmp "$oldv" "$newv")" in
    1) warn "gods-eye-view: upstream latest v$newv sorts below pinned v$oldv; not bumping"; return 0 ;;
  esac
  if [ "$MODE" = apply ]; then
    local oldh newh url
    oldh=$(first_hash_attr) || true
    [ -n "$oldh" ] || { fail "gods-eye-view: no hash attr found in $FILE"; return 0; }
    url="https://github.com/$repo/archive/${latest}.tar.gz"
    newh=$(prefetch_unpack_hash "$url") \
      || { warn "gods-eye-view: failed to prefetch unpacked hash for $latest; leaving at $old"; return 0; }
    rep "hash = \"$oldh\"" "hash = \"$newh\"" || return 0
  fi
  bump_var rev "$old" "$latest" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "gods-eye-view: bumped v$oldv -> v$newv"
  return 0
}

# koboldcpp: version is a literal in the URL (no version binding).
pin_koboldcpp() {
  local file=$ML/dev/agentics/koboldcpp.nix repo=LostRuins/koboldcpp
  begin koboldcpp "$file" || return 0
  local latest cur
  latest=$(cached "ghtag:$repo" gh_latest_tag "$repo") \
    || { warn "koboldcpp: could not determine latest GitHub release (unreachable?)"; return 0; }
  cur=$(url_version "releases/download/" "/koboldcpp-linux-x64") \
    || { fail "koboldcpp: version segment not found/unambiguous in $FILE"; return 0; }
  if [ "$latest" = "$cur" ]; then ok "koboldcpp: up-to-date ($cur)"; return 0; fi
  case "$(vercmp "${cur#v}" "${latest#v}")" in
    1) warn "koboldcpp: upstream $latest sorts below pinned $cur; not bumping"; return 0 ;;
  esac
  if [ "$MODE" = apply ]; then
    local oldh newh new_url
    oldh=$(hash_after "releases/download/$cur/koboldcpp-linux-x64")
    [ -n "$oldh" ] || { fail "koboldcpp: no hash attr found after URL in $FILE"; return 0; }
    new_url="https://github.com/$repo/releases/download/$latest/koboldcpp-linux-x64"
    newh=$(prefetch_url_hash "$new_url") \
      || { warn "koboldcpp: failed to prefetch hash for $latest; leaving at $cur"; return 0; }
    rep "hash = \"$oldh\"" "hash = \"$newh\"" || return 0
  fi
  rep "releases/download/$cur/koboldcpp-linux-x64" "releases/download/$latest/koboldcpp-linux-x64" || return 0
  rep_opt "# Upstream GitHub release binary ($cur)." "# Upstream GitHub release binary ($latest)."
  apply_file "$file" "$CONTENT" || return 0
  ok "koboldcpp: bumped $cur -> $latest"
  return 0
}

pin_pi-antigravity() {
  local file=packages/omp/pi-antigravity.nix pkg=pi-antigravity
  begin pi-antigravity "$file" || return 0
  local latest int oldh cur
  latest=$(cached "npmlat:$pkg" npm_latest "$pkg") \
    || { warn "pi-antigravity: npm registry unreachable"; return 0; }
  cur=$(var_binding version) \
    || { fail "pi-antigravity: 'version' binding not found/unambiguous in $FILE"; return 0; }
  if [ "$latest" = "$cur" ]; then ok "pi-antigravity: up-to-date (v$cur)"; return 0; fi
  case "$(vercmp "$cur" "$latest")" in
    1) warn "pi-antigravity: latest v$latest sorts below pinned v$cur; not bumping"; return 0 ;;
  esac
  int=$(cached "npmint:$pkg:$latest" npm_integrity "$pkg" "$latest")
  is_sri "$int" || { fail pi-antigravity "registry integrity malformed: '$int'"; return 0; }
  oldh=$(hash_after 'url = "https://registry.npmjs.org/pi-antigravity/-/pi-antigravity-${version}.tgz"')
  [ -n "$oldh" ] || { fail "pi-antigravity: no hash attr found after the pi-antigravity URL"; return 0; }
  bump_var version "$cur" "$latest" || return 0
  rep "hash = \"$oldh\"" "hash = \"$int\"" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "pi-antigravity: bumped v$cur -> v$latest"
  return 0
}

# undici: literal version in URL + hash, runtime dep of pi-antigravity.
pin_undici() {
  local file=packages/omp/pi-antigravity.nix pkg=undici
  begin undici "$file" || return 0
  local latest int oldh cur
  latest=$(cached "npmlat:$pkg" npm_latest "$pkg") \
    || { warn "undici: npm registry unreachable"; return 0; }
  cur=$(url_version "undici/-/undici-" ".tgz") \
    || { fail "undici: version segment not found/unambiguous in $FILE"; return 0; }
  if [ "$latest" = "$cur" ]; then ok "undici: up-to-date (v$cur)"; return 0; fi
  case "$(vercmp "$cur" "$latest")" in
    1) warn "undici: latest v$latest sorts below pinned v$cur; not bumping"; return 0 ;;
  esac
  int=$(cached "npmint:$pkg:$latest" npm_integrity "$pkg" "$latest")
  is_sri "$int" || { fail undici "registry integrity malformed: '$int'"; return 0; }
  oldh=$(hash_after "undici/-/undici-${cur}.tgz")
  [ -n "$oldh" ] || { fail "undici: no hash attr found after the undici URL"; return 0; }
  rep "undici/-/undici-${cur}.tgz" "undici/-/undici-${latest}.tgz" || return 0
  rep "hash = \"$oldh\"" "hash = \"$int\"" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "undici: bumped v$cur -> v$latest"
  warn "undici: runtime dep pinned for pi-antigravity — verify compatibility with v$latest"
  return 0
}

# ---------------------------------------------------------------------------
# pins — warn-only (big artifacts; NEVER edited by this script)
# ---------------------------------------------------------------------------

pin_ninfer-turbo-v2() { drv_hf ninfer-turbo-v2 "$NINFER" \
  "amynporb/Qwen3.8-27B-TURBO-NInfer/resolve/main/qwen38_turbo_sm86.ninfer"; }

pin_ninfer-bonsai2() { info "ninfer-bonsai2: pinned-commit HF artifact — static, skipped"; }

pin_ninfer-bonsai2-heretic() { drv_hf ninfer-bonsai2-heretic "$NINFER" \
  "emiltsoi/Ternary-Bonsai-2-27B-Uncensored-Heretic-NInfer/resolve/main/Ternary-Bonsai-2-27B-Heretic-ninfer.ninfer"; }

pin_ninfer-inkling() { info "ninfer-inkling: pinned-commit HF artifact — static, skipped"; }

pin_ninfer-inkling-abl() { drv_hf ninfer-inkling-abl "$NINFER" \
  "satellitedown/Inkling-2-Mini-abliterated-ingine/resolve/main/inkling-2-mini-abliterated.safetensors"; }

# ninfer-all tarball: literal dated release tag; upstream deletes releases —
# report-only either way (multi-GB artifact).
pin_ninfer-all-tarball() {
  local repo=iamwavecut/ninfer-all
  begin ninfer-all-tarball "$NINFER" || return 0
  local pinned
  pinned=$(url_version "releases/download/" "/ninfer-linux-x64-") \
    || { fail "ninfer-all-tarball: pinned tag not found/unambiguous in $FILE"; return 0; }
  local latest
  latest=$(cached "ghtag:$repo" gh_latest_tag "$repo")
  if [ -z "$latest" ]; then
    warn "ninfer-all-tarball: could not determine latest release (frequently deleted upstream); pinned $pinned"
  elif [ "$latest" = "$pinned" ] || [ "${latest#v}" = "$pinned" ]; then
    ok "ninfer-all-tarball: up-to-date ($pinned)"
  else
    warn "ninfer-all-tarball: upstream latest release is $latest (pinned $pinned); manual re-pin required (multi-GB artifact)"
  fi
  return 0
}

# ---------------------------------------------------------------------------
# pins — static / out of scope (info only, never edited)
# ---------------------------------------------------------------------------

pin_terabox()          { info "terabox: static pin (plain-site, no upstream API) — skipped"; }
pin_f95zone-library()  { info "f95zone-library: static pin (Cloudflare-fronted, no upstream API) — skipped"; }
pin_omp()              { info "omp: own updater (packages/omp/release.nix + update.sh, run by nh wrapper) — skipped"; }
pin_emeraldian()       { info "emeraldian: static rev pin, not automated — skipped"; }
pin_ninfer-qwen38()    { info "ninfer-qwen38: pinned-commit HF artifact — static, skipped"; }
pin_ninfer-qwen4()     { info "ninfer-qwen4: pinned-commit HF artifact — static, skipped (ninfer/default.nix is NEVER edited here)"; }
pin_ninfer-qwen4-ngram() { info "ninfer-qwen4-ngram: pinned-commit HF artifact — static, skipped"; }
pin_nvidia-kmod-src()  { info "nvidia-kmod-src: static nv binding (no upstream API) — skipped"; }
pin_nvidia-utils()     { info "nvidia-utils: static nv binding (archive.archlinux.org) — skipped"; }

# ---------------------------------------------------------------------------
# dispatch
# ---------------------------------------------------------------------------

# Frozen pins: listed in PINS (so --lint still reports their drift) but
# never edited. wlib v1.1.0 refactored api.py into core/api_mixins/*.py,
# which breaks every hunk of wlib-extension-permissions.patch; bumping
# back onto that refactor requires a patch rework first (2026-12-07).
FROZEN_PINS=(wlib)

run_pin() {
  local name=$1 o found=""
  if [ "${#ONLY[@]}" -gt 0 ]; then
    for o in "${ONLY[@]}"; do [ "$o" = "$name" ] && found=1; done
    [ -n "$found" ] || return 0
  fi
  ONLYHIT=1
  for o in "${FROZEN_PINS[@]}"; do
    [ "$o" = "$name" ] && { info "$name: frozen (patch rework pending) — not bumped"; return 0; }
  done
  "pin_$name"
}

PINS=(
  gnirehtet openrig openidea tfm-tui romi rpgmaker-linux rpgmaker-mkxpz wlib
  risuai lark-cli zalo deckcraft gridcraft wordcraft tabularis world-monitor
  cli-proxy-api learnharness
  disco codev-code codev-ai pi-reasonix omp-antigravity-acp-provider
  rp lemonhunt gods-eye-view koboldcpp pi-antigravity undici
  ninfer-turbo-v2 ninfer-all-tarball ninfer-bonsai2 ninfer-bonsai2-heretic
  ninfer-inkling ninfer-inkling-abl
  terabox f95zone-library omp emeraldian ninfer-qwen38 ninfer-qwen4
  ninfer-qwen4-ngram nvidia-kmod-src nvidia-utils
)

for name in "${PINS[@]}"; do
  run_pin "$name"
done

printf '# summary: %d ok, %d warn, %d fail\n' "$N_OK" "$N_WARN" "$N_FAIL"

if [ "${#ONLY[@]}" -gt 0 ] && [ "$ONLYHIT" -eq 0 ]; then
  printf 'no pin matched --only: %s\n' "${ONLY[*]}" >&2
  exit 2
fi

# --lint is the CI drift check: report only, always exit 0.
[ "$MODE" = lint ] && exit 0
[ "$FAILED" -eq 0 ] && exit 0
exit 1
