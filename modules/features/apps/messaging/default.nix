{den, ...}: {
  den.aspects.apps.messaging = {
    includes = [
      den.aspects.apps.messaging.discord
      # lark-cli un-included (2026-11-10 user request); zalo un-included in
      # the umbrella — hosts include it explicitly (2026-12-16). Aspects stay
      # declared in their files.
      den.aspects.apps.messaging.telegram
    ];
  };
}
