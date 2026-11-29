{den, ...}: {
  den.aspects.apps.file-managers = {
    includes = [
      den.aspects.apps.file-managers.nemo
      # luciole (2026-11-30 user request): nemo replacement (legion host).
      den.aspects.apps.file-managers.luciole
      den.aspects.apps.file-managers.pcmanfm
      den.aspects.apps.file-managers.tfm
      den.aspects.apps.file-managers.yazi
    ];
  };
}
