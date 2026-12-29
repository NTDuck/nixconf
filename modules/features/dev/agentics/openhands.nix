{den, ...}: {
  # OpenHands Agent Canvas (https://github.com/OpenHands/OpenHands) — Docker
  # sandbox mode. Official image: ghcr.io/openhands/agent-canvas (1.60.0).
  # Digest-pinned in the image ref so the OCI runtime pulls exactly this index,
  # immune to upstream drift of floating tags.
  den.aspects.dev.agentics.openhands = {
    nixos = {
      config,
      pkgs,
      ...
    }: {
      virtualisation.oci-containers.containers.openhands = {
        image = "ghcr.io/openhands/agent-canvas@sha256:79aa3f1fc18b0dce1d21f075e57c7530ab8fd790ec9b1d68c5388a9cbdb54d1b";

        # Loopback-only bind (upstream quickstart posture). Keep this bound to
        # 127.0.0.1 while AGENT_CANVAS_ALLOW_LAN_SESSION_KEY=true is set.
        ports = ["127.0.0.1:8000:8000"];

        volumes = [
          # Named volume retains settings, secrets, and conversations across
          # container rebuilds/removals.
          "openhands-state:/home/openhands/.openhands"
          # Mount local projects directory into the container workspace.
          # Note: the container runs as uid 10001; grant write access via ACLs
          # or ownership on directories/repos you want OpenHands to edit.
          "${config.users.users.ayin.home}/projs:/projects"
        ];

        environment = {
          # Embeds the session key into the frontend HTML for the local Docker
          # quickstart. Safe because the published port is loopback-only.
          AGENT_CANVAS_ALLOW_LAN_SESSION_KEY = "true";
        };

        extraOptions = [
          # Allow reaching host-side inference servers (e.g. llama-cpp/ninfer)
          # from inside the container via host.docker.internal.
          "--add-host=host.docker.internal:host-gateway"
        ];
      };

      # Grant uid 10001 (the OpenHands container user) ACL write access to
      # ~/projs so the startup write-probe on /projects succeeds.
      # Individual repos inside still need u:10001:rwx ACLs (or ownership)
      # if you want OpenHands to edit them.
      systemd.tmpfiles.rules = [
        "a+ ${config.users.users.ayin.home}/projs - - - - u:10001:rwx"
      ];

      # Terminal invocation (matches sillytavern / gemini-web2api-go pattern):
      # waits for the loopback port, opens the Agent Canvas UI, and streams
      # the container unit journal (Ctrl+C stops the stream, browser stays open).
      environment.systemPackages = [
        (pkgs.writeShellScriptBin "openhands" ''
          port=8000
          unit="${config.virtualisation.oci-containers.containers.openhands.serviceName}"
          for _ in $(seq 1 30); do
            if (exec 3<>"/dev/tcp/127.0.0.1/$port") 2>/dev/null; then
              ${pkgs.xdg-utils}/bin/xdg-open "http://127.0.0.1:$port/canvas" >/dev/null
              echo "openhands: streaming $unit logs — Ctrl+C to stop (browser stays open)"
              exec ${pkgs.systemd}/bin/journalctl --no-pager -n 20 -fu "$unit"
            fi
            sleep 0.5
          done
          echo "openhands: http://127.0.0.1:$port not reachable after 15s — check: systemctl status $unit" >&2
          exit 1
        '')
      ];
    };
  };
}
