/*
gpu-unlock (https://github.com/Zagitta/gpu-unlock) — pre-driver GA102
BF16 Tensor Core unlock for the ADT-UT3G RTX 3090 eGPU.

The kernel module is opt-in via kernel cmdline: without
`gpu_unlock.targets=` it touches nothing, so keeping the module in the
initrd is inert until the param is present. `targets=all` is safe here:
the module matches by PCI device ID (GA102 0x220x-0x222f / GA104
0x248x-0x24e0 GeForce/CMP only, main.c supported_ids[]), the laptop's
RTX 3060 (GA106, 10de:2560) is absent from the table and is skipped.
No BDF is hardcoded: the 3090's TB4 bus position (currently
0000:06:00.0) can shift between boots.
*/
{
  den.aspects.lenovo-legion-16iah7h-PF3XJ8SP = {
    nixos = {
      config,
      lib,
      pkgs,
      ...
    }: let
      version = "1.0.0";
      # Upstream HEAD 2026-10-21 "Add support me info" (tree 2f4c19d);
      # bb1088b added the remaining GA102/GA104 device ids.
      rev = "1799023e1d16dd1e58a7fc85823579fe93281e1a";
      src = pkgs.fetchzip {
        url = "https://github.com/Zagitta/gpu-unlock/archive/${rev}.tar.gz";
        hash = "sha256-cVEyS91D8Yex+uZfYG5MoANfIH6C/6dibaJ9GHF7rEk=";
      };

      # The unlock payload is NVIDIA-signed firmware (pinned to 610.43.03,
      # accepted by GA102 because NVIDIA never burned anti-rollback fuses
      # for that boot asset generation). Upstream does not ship binaries:
      # the V67 image is byte-generated (SHA-256 self-checked in
      # generate_v67.py), the booter/GSP-boot blobs are extracted from
      # NVIDIA's 610.43.03 open-kernel source and nvidia-utils package,
      # each against pinned hashes. gsp_ga10x.bin (84 MB) is the shared
      # GSP image the temporary SEC2 boot runs against.
      nv = "610.43.03";
      gpu-unlock-firmware =
        pkgs.runCommand "gpu-unlock-firmware-${version}"
        {
          # generate_v67.py decompresses the nvidia-utils .pkg.tar.zst
          # via the zstd CLI.
          nativeBuildInputs = [pkgs.zstd];
        }
        ''
          mkdir -p nvsrc assets
          tar -xf ${
            pkgs.fetchurl {
              url = "https://download.nvidia.com/XFree86/NVIDIA-kernel-module-source/NVIDIA-kernel-module-source-${nv}.tar.xz";
              sha256 = "7e118923c7a23edc36114d63273a46e3e04e9af98695a42203e7ac2dfe9fc1dc";
            }
          } -C nvsrc
          # 2026-11-19: archive.cachyos.org was re-setup and serves an HTML
          # placeholder for every path, breaking the pinned v3 package.
          # Repinned to Arch's permanent archive (same fix as upstream
          # gpu-unlock-ada PR #151): the x86_64 (non-v3) package carries
          # byte-identical firmware blobs (gsp_ga10x 57237362…, license
          # c692fb14… — only userland binaries differ, which we never extract).
          # generate_v67.py self-checks PACKAGE_SHA256, a constant pinned to
          # the retired v3 hash; upstream main later deleted the constant
          # instead of repinning, so run a patched copy here. The patched copy
          # also keeps MANIFEST = Path(__file__).with_name(...) resolving.
          mkdir gen
          cp ${src}/firmware/generate_v67.py ${src}/firmware/artifacts-610.43.03.json gen/
          sed -i 's/PACKAGE_SHA256 = "e17e7c92eeffa178b0fe1f40eb17a47095f8fc3ce4a77bf115cf5bd5a4df86e9"/PACKAGE_SHA256 = "c3367ff68632ac7daf6ca50ef7cbdd1cb5d09f7fe0b26125b312c73e52a34cf4"/' gen/generate_v67.py
          ${pkgs.python3.interpreter} gen/generate_v67.py ${
            pkgs.fetchurl {
              url = "https://archive.archlinux.org/packages/n/nvidia-utils/nvidia-utils-${nv}-1-x86_64.pkg.tar.zst";
              sha256 = "c3367ff68632ac7daf6ca50ef7cbdd1cb5d09f7fe0b26125b312c73e52a34cf4";
            }
          } assets
          ${pkgs.python3.interpreter} ${src}/firmware/extract_boot_assets.py nvsrc/NVIDIA-kernel-module-source-${nv} assets

          mkdir -p $out/lib/firmware/gpu-unlock/${nv}
          for f in booter_load_ga102.bin gsp_ga10x.bin gsp_boot_ga102.bin \
                   gsp_boot_desc_ga102.bin v67-ga102-${nv}.bin; do
            cp assets/$f $out/lib/firmware/gpu-unlock/${nv}/$f
          done
        '';

      kernelPackages = config.boot.kernelPackages;
      kernel = config.boot.kernelPackages.kernel;

      # Out-of-tree modules must be built with kernel.stdenv (GCC 16 on CachyOS
      # 7.3.0) rather than pkgs.stdenv (GCC 15), otherwise compiler-dependent
      # header constructs (such as __counted_by_ptr in topology.h) cause build failure.
      gpu-unlock = kernel.stdenv.mkDerivation {
        pname = "gpu-unlock";
        inherit version;

        inherit src;
        sourceRoot = "source/kernel/gpu_unlock";

        nativeBuildInputs = kernel.moduleBuildDependencies or [];
        # Upstream Makefile's `all` delegates: make -C "$(KDIR)" M="$(CURDIR)"
        # modules. kernel.makeFlags must NOT be forwarded — those are in-tree
        # flags (O=$(buildRoot) …) that break the delegation make.
        # kernelPackages.kernelModuleMakeFlags (26.11, broadcom-sta pattern)
        # brings commonMakeFlags' kmodigest cmd_sign override: without it,
        # modules_install emits no <name>.ko.cer and 26.11's kernel-modules
        # aggregator aborts ("cat: kernel/drivers/misc/gpu_unlock.ko.cer:
        # No such file or directory", hit 2026-12-04).
        makeFlags =
          kernelPackages.kernelModuleMakeFlags
          ++ [
            "KDIR=${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
            "INSTALL_MOD_PATH=${placeholder "out"}"
            "INSTALL_MOD_DIR=kernel/drivers/misc"
          ];
        # kbuild's modules_install (not a bare `install`) is the step that
        # signs and emits the .ko.cer certificate. The path stays inside
        # kernel/ — NOT extra/: nvidia.ko (kernel/drivers/video/) reaches
        # the initrd, but every module installed under extra/ (gpu_unlock,
        # lenovo_legion, acpi_call) was silently dropped from the initrd
        # copy list — the stage-1 module resolution saw only paths inside
        # kernel/. Installing into the kernel/ subtree mirrors the nvidia
        # out-of-tree precedent and depmod indexes it identically.
        installTargets = ["modules_install"];
        installFlags = [
          "-C"
          "${kernel.dev}/lib/modules/${kernel.modDirVersion}/build"
          "M=$(PWD)"
        ];

        passthru = {inherit gpu-unlock-firmware;};
        meta = with lib; {
          description = "Pre-driver GA102/GA104 BF16 Tensor Core unlock kernel module";
          homepage = "https://github.com/Zagitta/gpu-unlock";
          license = licenses.gpl2Only;
          platforms = ["x86_64-linux"];
        };
      };
    in {
      boot.extraModulePackages = [gpu-unlock];

      # Stage-1 order is the whole game: gpu_unlock must FLR/unlock the
      # 3090 before nvidia.ko ever binds. The 2026-10-23 cold-boot hangs
      # proved that binding nvidia in stage 1 is unsafe regardless of
      # ordering: the FLR's tunnel bounce (Dock Link Down → thunderbolt
      # reconnect, ~5s) wedges the 3090 during stage-1 RM init
      # (nvidia.nix has the timeline). nvidia therefore loads only in
      # stage 2. gpu_unlock stays in stage 1 so the payload+FLR run
      # before anything touches the card, and udev-trigger coldplug waits
      # for the dock to re-link before it can probe nvidia onto the
      # re-enumerated 3090.
      boot.initrd.kernelModules = lib.mkBefore ["gpu_unlock"];

      # The FLR severs the TB4 tunnel ~5s AFTER it returns (boot -1:
      # FLR 09:13:13, Slot(3) Link Down 09:13:18), and the card is
      # enumerable again immediately — so a plain presence poll exits
      # mid-window and coldplugs into the bounce. Require the GA102 to
      # be continuously present for 10s; on warm boots gpu_unlock hits
      # the WPR2 guard, never FLRs, and the unit exits instantly.
      boot.initrd.systemd.units."systemd-udev-trigger.service" = {
        overrideStrategy = "asDropin";
        text = ''
          [Unit]
          After=systemd-modules-load.service
          Wants=egpu-settle.service
        '';
      };

      boot.initrd.systemd.units."egpu-settle.service" = {
        text = let
          settle = pkgs.writeShellScript "egpu-settle" ''
            # Warm boot: gpu_unlock logged the WPR2 abort instead of
            # "unlocked" — no FLR happened, nothing to wait for.
            grep -aq "gpu_unlock: unlocked" /dev/kmsg || exit 0
            # Cold boot: wait until the 3090 (GA102 10de:2204; BDF can
            # shift across re-enumerations) has been present on the bus
            # for 10 consecutive seconds — a tunnel bounce zeroes the
            # counter, so coldplug can't run mid-bounce.
            stable=0
            deadline=$(( $(cut -d. -f1 /proc/uptime) + 45 ))
            while [ "$(cut -d. -f1 /proc/uptime)" -lt "$deadline" ]; do
              found=0
              for d in /sys/bus/pci/devices/*/; do
                if [ "$(cat "$d/vendor" 2>/dev/null)" = "0x10de" ] \
                   && [ "$(cat "$d/device" 2>/dev/null)" = "0x2204" ]; then
                  found=1
                  break
                fi
              done
              if [ "$found" = 1 ]; then stable=$((stable + 1)); else stable=0; fi
              [ "$stable" -ge 10 ] && exit 0
              sleep 1
            done
            echo "egpu-settle: 3090 unstable 45s post-FLR; continuing"
            exit 0
          '';
        in ''
          [Unit]
          Description=Wait for ADT-UT4G tunnel re-link after gpu_unlock FLR
          DefaultDependencies=no
          ConditionKernelCommandLine=gpu_unlock.targets
          BindsTo=systemd-modules-load.service
          After=systemd-modules-load.service
          Before=systemd-udev-trigger.service

          [Service]
          Type=oneshot
          RemainAfterExit=yes
          TimeoutStartSec=90s
          ExecStart=${settle}
        '';
      };

      # request_firmware() paths are hardcoded in unlock_610.c under
      # gpu-unlock/610.43.03/; extraFirmwarePaths copies them into the
      # initrd relative to ${hardware.firmware}/lib/firmware.
      hardware.firmware = [gpu-unlock-firmware];
      boot.initrd.extraFirmwarePaths = [
        "gpu-unlock/${nv}/booter_load_ga102.bin"
        "gpu-unlock/${nv}/v67-ga102-${nv}.bin"
        "gpu-unlock/${nv}/gsp_ga10x.bin"
        "gpu-unlock/${nv}/gsp_boot_ga102.bin"
        "gpu-unlock/${nv}/gsp_boot_desc_ga102.bin"
      ];

      boot.kernelParams = ["gpu_unlock.targets=all"];

      # Real-system DRM coldplug safety net (added 2026-11-12). On the
      # 2026-11-11 20:57 boot the initrd reordering above worked, but the
      # real system's /dev/dri/{card0,card1,renderD128,renderD129} node
      # creation raced the nvidia module load: sysfs had card0/card1/
      # renderD128, /dev/dri had NOTHING. Chromium's GPU process then
      # failed to open dri_gbm.so (MESA-LOADER Permission denied) and
      # vesktop opened with no window (GPU process launch error_code=1002).
      # This unit re-writes the drm uevents once post-boot; udev then
      # (re)creates any missing nodes. Idempotent, and exit 0 when all
      # render nodes already exist so it costs nothing on healthy boots.
      systemd.services.drm-coldplug = {
        description = "Re-trigger DRM uevents if /dev/dri nodes are missing";
        wantedBy = ["multi-user.target"];
        after = ["systemd-udev-trigger.service" "systemd-modules-load.service"];
        wants = ["systemd-udevd.service"];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = let
            coldplug = pkgs.writeShellScript "drm-coldplug" ''
              missing=0
              for m in /sys/class/drm/renderD*; do
                [ -e "$m" ] || continue
                node="/dev/$(basename "$m")"
                [ -e "$node" ] || missing=1
              done
              # Also require at least one card node when any card exists.
              if ls /sys/class/drm/card[0-9] >/dev/null 2>&1; then
                for c in /sys/class/drm/card[0-9]; do
                  [ -e "/dev/$(basename "$c")" ] || missing=1
                done
              fi
              if [ "$missing" = 0 ]; then
                echo "drm-coldplug: all /dev/dri nodes present"
                exit 0
              fi
              echo "drm-coldplug: missing /dev/dri nodes; re-triggering drm uevents"
              udevadm trigger -c add -s drm
              udevadm settle
            '';
          in "${coldplug}";
        };
      };
    };
  };
}
