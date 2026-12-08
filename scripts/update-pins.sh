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
# * Hash-bump-only pins (GitHub release artifacts, git revs, big model files)
#   are WARN-ONLY: the version/rev is bumped and a warning printed; the next
#   `nix build` fails with the actual-vs-expected hash and the operator pastes
#   the got-hash (or `nix hash url`). This script NEVER prefetches artifacts.
#
# * NEVER touched, ever:
#     - modules/hosts/lenovo-legion-16iah7h-PF3XJ8SP/private/dev/agentics/
#       ninfer/default.nix rows 36/43/44 (pinned-commit artifacts) — the file
#       is owned by the ninfer module task; this script only READS it.
#     - sillytavern.nix container digest pin (out of scope).
#     - omp (harnesses/omp/_release.nix): has its own updater, run first by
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

# GitHub release pin: bump only the version binding; hash is NOT free for
# release artifacts -> warn (nix build reports the got-hash for prefetching).
drv_ghver() { # name file var owner/repo [extrawarn]
  local name=$1 file=$2 var=$3 repo=$4 extra=${5:-}
  begin "$name" "$file" || return 0
  local latest old
  # The pin's URL template as written in the file (first fetchurl URL on
  # the version binding's fetchurl block): used by the asset-rename probe
  # below. `ver = "..."` is substituted with the candidate version.
  local URL_TEMPLATE
  URL_TEMPLATE=$(printf '%s' "$CONTENT" | grep -oE 'https://github\.com/[^"]*' | head -n1)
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
  # Asset-rename guard (2026-12-07 wlib lesson): a tag bump can silently
  # rename the release asset (wlib v1.1.0 dropped "-linux-x86_64" from
  # the AppImage name), leaving the pinned URL 404 at BUILD time — far
  # after this script ran. Probe the template URL with the new version
  # substituted; a 404 keeps the version UNBUMPED (fail so the operator
  # rewrites the URL template by hand) instead of shipping a broken pin.
  if [ -n "${URL_TEMPLATE:-}" ]; then
    # The template interpolates the version under some name (${version},
    # ${larkVersion}, ...). sed -E, not bash ${//}: the bash pattern
    # [a-zA-Z_][a-zA-Z0-9_.]* is a GLOB and greedily eats across two
    # ${...} holes ("wLib-v${version}" -> "v1.1.0-linux-x86_64", 404ing
    # a live asset — 2026-12-08 probe test). A template carrying any
    # OTHER variable (e.g. an arch map) gets that hole filled with the
    # version too, which mismatches the real asset URL, 404s, and fails
    # closed — acceptable (it only skips the
    # automated bump, same as a 404 would).
    local probe_url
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
  bump_var "$var" "$old" "$latest" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "$name: bumped v$oldv -> v$newv"
  warn "$name: version bumped; artifact hash needs nix-prefetch ('nix build' will fail with the got-hash until then)"
  if [ -n "$extra" ]; then warn "$name: $extra"; fi
  return 0
}

# fetchFromGitHub/fetchzip main-HEAD rev pin: bump rev, hash warn.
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
  bump_var rev "$old" "$rev" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "$name: bumped rev ${old:0:7} -> ${rev:0:7}"
  warn "$name: rev bumped; fetchFromGitHub hash needs nix-prefetch ('nix build' will fail with the got-hash until then)"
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

pin_gnirehtet()      { drv_ghver gnirehtet      $MF/apps/gnirehtet.nix version Genymobile/gnirehtet; }
pin_openidea()       { drv_ghver openidea       $MF/apps/editors/openidea.nix version l0ng-ai/openidea; }
pin_tfm-tui()        { drv_ghver tfm-tui        $MF/apps/file-managers/tfm.nix version clarkarch/tfm-tui; }
pin_romi()           { drv_ghver romi           $MF/apps/gaming/romi.nix version TitaniteScale/romi; }
pin_rpgmaker-linux() { drv_ghver rpgmaker-linux $MF/apps/gaming/rpgmakermlinux-cicpoffs.nix version bakustarver/rpgmakermlinux-cicpoffs; }
pin_wlib()           { drv_ghver wlib           $MF/apps/gaming/wlib.nix version kirin-3/wLib; }
pin_risuai()         { drv_ghver risuai         $MF/apps/gaming/roleplaying/risuai.nix version kwaroran/RisuAI; }
pin_lark-cli()       { drv_ghver lark-cli       $MF/apps/messaging/lark-cli.nix larkVersion larksuite/cli; }
pin_zalo()           { drv_ghver zalo           $MF/apps/messaging/zalo.nix version realdtn2/zalo-linux-2026; }
pin_deckcraft()      { drv_ghver deckcraft      $MF/apps/office/deckcraft.nix version storytold/deckcraft; }
pin_gridcraft()      { drv_ghver gridcraft      $MF/apps/office/gridcraft.nix version storytold/gridcraft; }
pin_wordcraft()      { drv_ghver wordcraft      $MF/apps/office/wordcraft.nix version storytold/wordcraft; }
pin_tabularis()      { drv_ghver tabularis      $MF/apps/sql/tabularis.nix version TabularisDB/tabularis; }
pin_world-monitor()  { drv_ghver world-monitor  $MF/apps/world-monitor.nix version koala73/worldmonitor; }
pin_cli-proxy-api()  { drv_ghver cli-proxy-api  $MF/dev/agentics/cliproxyapi.nix version router-for-me/CLIProxyAPI; }
pin_learnharness()   { drv_ghver learnharness   $MF/dev/agentics/harnesses/learnharness.nix version amosblomqvist/learnharness; }

pin_openrig() {
  drv_ghver openrig $MF/apps/openrig.nix version mvschwarz/openrig \
    "regenerate openrig-lock.json (bun2nix) after bumping; srcHash/npmDepsHash untouched here"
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
  bump_var discoVersion "$cur" "$latest" || return 0
  rep "hash = \"$oldh\"" "hash = \"$int\"" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "disco: bumped v$cur -> v$latest"
  warn "disco: npmDepsHash may need update (nix build reports it)"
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
  bump_var version "$cur" "$latest" || return 0
  rep "hash = \"$oldh\"" "hash = \"$int\"" || return 0
  apply_file "$file" "$CONTENT" || return 0
  ok "codev-ai: bumped v$cur -> v$latest"
  warn "codev-ai: npmDepsHash may need update (nix build reports it)"
  return 0
}

# pi-reasonix is pinned in THREE files (aspect + two host harness files);
# bump all three atomically or none — the in-memory transforms all run before
# the first write, so a missing anchor anywhere leaves every file untouched.
pin_pi-reasonix() {
  local f1=$MF/dev/agentics/harnesses/omp/_pi-reasonix.nix
  local f2=$MD/dev/agentics/harnesses/oh-my-pi.nix
  local f3=$ML/dev/agentics/harnesses/oh-my-pi.nix
  local pkg=pi-reasonix
  local latest int
  latest=$(cached "npmlat:$pkg" npm_latest "$pkg") \
    || { warn "pi-reasonix: npm registry unreachable"; return 0; }
  # current version + hash from the first file; all three must carry the
  # same binding/hash (they are kept in lockstep).
  begin pi-reasonix "$f1" || return 0
  local cur oldhash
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
  local c1 c2 c3
  bump_var version "$cur" "$latest" && rep "hash = \"$oldhash\"" "hash = \"$int\"" || return 0
  c1=$CONTENT
  begin pi-reasonix "$f2" || return 0
  bump_var version "$cur" "$latest" && rep "hash = \"$oldhash\"" "hash = \"$int\"" || return 0
  c2=$CONTENT
  begin pi-reasonix "$f3" || return 0
  bump_var version "$cur" "$latest" && rep "hash = \"$oldhash\"" "hash = \"$int\"" || return 0
  c3=$CONTENT
  apply_file "$f1" "$c1" || return 0
  apply_file "$f2" "$c2" || return 0
  apply_file "$f3" "$c3" || return 0
  ok "pi-reasonix: bumped v$cur -> v$latest (3 files in lockstep)"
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
pin_lemonhunt() { drv_ghrev lemonhunt   $MF/apps/lemonhunt/default.nix thebanri/limoni; }
pin_gpu-unlock() { drv_ghrev gpu-unlock $ML/firmware/gpu-unlock.nix Zagitta/gpu-unlock; }

# gods-eye-view: rev IS the release tag string.
pin_gods-eye-view() { drv_ghver gods-eye-view $MF/apps/gods-eye-view/default.nix rev bilawalsidhu/gods-eye-view; }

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
  rep "releases/download/$cur/koboldcpp-linux-x64" "releases/download/$latest/koboldcpp-linux-x64" || return 0
  rep_opt "# Upstream GitHub release binary ($cur)." "# Upstream GitHub release binary ($latest)."
  apply_file "$file" "$CONTENT" || return 0
  ok "koboldcpp: bumped $cur -> $latest"
  warn "koboldcpp: version bumped; hash needs nix-prefetch ('nix build' will fail with the got-hash until then)"
  return 0
}

pin_pi-antigravity() {
  local file=$ML/dev/agentics/harnesses/oh-my-pi.nix pkg=pi-antigravity
  begin pi-antigravity "$file" || return 0
  local latest int oldh cur
  latest=$(cached "npmlat:$pkg" npm_latest "$pkg") \
    || { warn "pi-antigravity: npm registry unreachable"; return 0; }
  # pname-anchored: this file has two `version =` bindings (reasonix + this).
  cur=$(var_binding_after 'pname = "pi-antigravity";' version) \
    || { fail "pi-antigravity: 'version' binding after pname not found/unambiguous in $FILE"; return 0; }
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
  local file=$ML/dev/agentics/harnesses/oh-my-pi.nix pkg=undici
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

pin_ninfer-bonsai2() { drv_hf ninfer-bonsai2 "$NINFER" \
  "WarlaxZ/Ternary-Bonsai-2-27B-NInfer-3090/resolve/main/bonsai2_27b.ninfer"; }

pin_ninfer-bonsai2-heretic() { drv_hf ninfer-bonsai2-heretic "$NINFER" \
  "emiltsoi/Ternary-Bonsai-2-27B-Uncensored-Heretic-NInfer/resolve/main/Ternary-Bonsai-2-27B-Heretic-ninfer.ninfer"; }

pin_ninfer-inkling() { drv_hf ninfer-inkling "$NINFER" \
  "WaveCut/Inkling-2-Mini-UD-IQ4_XS-NInfer-v3/resolve/main/Inkling-2-Mini-UD-IQ4_XS-ninfer-v3.ninfer"; }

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
pin_omp()              { info "omp: own updater (_release.nix/_update.sh, run by nh wrapper) — skipped"; }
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
