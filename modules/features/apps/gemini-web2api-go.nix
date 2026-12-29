# gemini-web2api-go (https://github.com/zexadev/gemini-web2api-go) —
# self-hosted reverse proxy that turns the Gemini web UI into an
# OpenAI-compatible /v1/chat/completions API. Single Go binary; admin
# dashboard; cookies managed at runtime through the dashboard and stored in
# the container's SQLite DB.
#
# Container via virtualisation.oci-containers (2026-12-29, replacing the
# hand-rolled podman unit): backend defaults to "podman" for
# stateVersion >= 22.05 and supports docker too, so no global backend flip
# is needed; the system.virtualization aspect already includes both runtimes.
# Digest-pinned like sillytavern so the pull is exactly this index — immune
# to upstream drift of the floating `latest` tag.
#
# RUNTIME CONFIG GOES IN THE DASHBOARD, NOT HERE: tuning (rate limits,
# retries, TLS fingerprint), credentials (API key, Google cookies) and the
# admin token all live in the panel backed by the DB. The compose env vars
# are optional lock-down switches; none are set by default so the first
# boot auto-generates the API key and the panel token stays empty (loopback
# bind only — compose's own comment marks unauthenticated non-loopback as
# unacceptable).
#
# DATA IS A NAMED VOLUME, NOT A BIND MOUNT (upstream compose comment): the
# image runs as uid 65532; a root-owned auto-created host dir breaks SQLite
# with `unable to open database file (14)`. Named volumes inherit the
# image's ownership. Upstream compose names it gw2a-data.
{den, ...}: {
  den.aspects.apps.gemini-web2api-go = {
    nixos = {
      pkgs,
      config,
      ...
    }: let
      port = 8083;
    in {
      virtualisation.oci-containers.containers.gemini-web2api = {
        image = "ghcr.io/zexadev/gemini-web2api-go@sha256:36e1a57cfcadba8531a44cfcf1a170e0228ce3cc92688576b96563d201f6d4e9";
        # Loopback-only publish (upstream compose posture): the admin
        # panel is unauthenticated by default, and /v1/* may hold the
        # auto-generated key; widening is a deliberate user act.
        ports = ["127.0.0.1:8083:8083"];
        # Named volume gw2a-data keeps /data owned by the image's
        # nonroot uid (see header).
        volumes = ["gw2a-data:/data"];
      };

      # Terminal invocation (pattern from the sillytavern aspect): CLI
      # command instead of a desktop entry. Waits briefly for the loopback
      # port, opens the admin dashboard quietly (xdg-open prints portal
      # noise on stdout), then streams the unit journal — Ctrl+C ends the
      # stream, the browser stays open. Absolute paths for xdg-open/
      # journalctl: writeShellScriptBin scripts get neither xdg-utils nor
      # systemd on their PATH.
      environment.systemPackages = [
        (pkgs.writeShellScriptBin "gemini-web2api" ''
          port=${toString port}
          unit="${config.virtualisation.oci-containers.containers.gemini-web2api.serviceName}"
          for _ in $(seq 1 20); do
            if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
              ${pkgs.xdg-utils}/bin/xdg-open "http://127.0.0.1:$port" >/dev/null
              echo "gemini-web2api: streaming $unit logs — Ctrl+C to stop (browser stays open)"
              exec ${pkgs.systemd}/bin/journalctl --no-pager -n 5 -fu "$unit"
            fi
            sleep 0.5
          done
          echo "gemini-web2api: http://127.0.0.1:$port not reachable after 10s — check: systemctl status $unit" >&2
          exit 1
        '')
      ];
    };
  };
}
