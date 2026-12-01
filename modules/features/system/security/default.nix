{den, ...}: {
  den.aspects.system.security = {
    includes = [
      den.aspects.system.security.clamav
    ];
  };
}
