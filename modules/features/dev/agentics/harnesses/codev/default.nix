{
  den,
  inputs,
  ...
}: {
  den.aspects.dev.agentics.harnesses.codev = {
    nixos = {
      pkgs,
      lib,
      ...
    }: let
      codevVersion = "1.18.23-8";
      codevSources = {
        x86_64-linux = {
          pkgName = "codev-code-linux-x64";
          hash = "sha512-i2pJ/ypnRBdqPHlUZ7vyMz0P4dRT0bisTAMI6+OZMVcEn5+c1kcty53Dnp9b87l2zC+DOx+YZ1jbXiJpKxoAkw==";
        };
        aarch64-linux = {
          pkgName = "codev-code-linux-arm64";
          hash = "sha512-zmyyQ3S5HAsAJTNCdMBLdRF1Vy+IX05IrNKsBcr1YThFWGsv8creherNsh1LcUsFtRya9YrFV+VXhFMSmyGqVQ==";
        };
        aarch64-darwin = {
          pkgName = "codev-code-darwin-arm64";
          hash = "sha512-pNjg6uHQoIJPf1S0Ru//uFiMEd8O/c2ZAQfw/FDk1RszXQuf18jkhox/v91vix6EfEIrwcu4O0Uj9FeODOdfnA==";
        };
        x86_64-darwin = {
          pkgName = "codev-code-darwin-x64";
          hash = "sha512-IH/iAIxVQMX2E5qlk02lSygvV5ZykUnz7U8y3nMuviESebPcyneS10MYrt7h+IlVdfum5HOklXglbwW+jk1Cxg==";
        };
      };

      systemSource =
        codevSources.${pkgs.stdenv.hostPlatform.system}
        or (throw "Unsupported system for codev-code: ${pkgs.stdenv.hostPlatform.system}");

      codev-code = pkgs.stdenv.mkDerivation {
        pname = "codev-code";
        version = codevVersion;

        src = pkgs.fetchurl {
          url = "https://registry.npmjs.org/${systemSource.pkgName}/-/${systemSource.pkgName}-${codevVersion}.tgz";
          inherit (systemSource) hash;
        };

        nativeBuildInputs = lib.optionals pkgs.stdenv.hostPlatform.isLinux [
          pkgs.autoPatchelfHook
        ];

        buildInputs = lib.optionals pkgs.stdenv.hostPlatform.isLinux [
          pkgs.stdenv.cc.cc.lib
          pkgs.zlib
        ];

        dontStrip = true;

        installPhase = ''
          runHook preInstall
          install -Dm755 bin/codev $out/bin/codev
          runHook postInstall
        '';

        meta = {
          description = "CoDev Code — AI coding agent TUI (OpenCode fork)";
          homepage = "https://github.com/mnguyencuny/codev";
          license = lib.licenses.mit;
          mainProgram = "codev";
          platforms = builtins.attrNames codevSources;
        };
      };
    in {
      environment.systemPackages = [
        codev-code
        (pkgs.unstable.buildNpmPackage rec {
          pname = "codev-ai";
          version = "0.6.4";

          src = pkgs.fetchurl {
            url = "https://registry.npmjs.org/codev-ai/-/codev-ai-${version}.tgz";
            hash = "sha512-riSRLTHswviXdEaiS9t6jooaYWpt82X72zVlmHpqQ1EwaeG4LekXnVJC1e6NK7SbWJO/dt51ZCjozDpy+qiEkg==";
          };

          postPatch = ''
            cp ${inputs.self}/modules/features/dev/agentics/harnesses/codev/package-lock.json package-lock.json
            # registry.npmjs.org over H2 resets mid-stream on lossy routes
            # (prefetch-npm-deps/isahc has no per-request fallback; a ~200-
            # tarball FOD needs one clean pass). npmmirror serves the same
            # content over a clean route (2026-10-01). cacache keys index by
            # URL, so npmDepsHash differs from the npmjs hash.
            sed -i 's#https://registry.npmjs.org/#https://registry.npmmirror.com/#g' package-lock.json
            ${pkgs.unstable.jq}/bin/jq '.scripts = {}' package.json > package.json.tmp && mv package.json.tmp package.json
          '';

          npmDepsHash = "sha256-JGRhI8gAiaO+Jk44okteUzGgecXfXpf3HoKKbF2/c+0=";
          dontNpmBuild = true;

          nativeBuildInputs = [pkgs.makeWrapper];

          postInstall = ''
            wrapProgram $out/bin/codevhub \
              --prefix PATH : "${lib.makeBinPath [codev-code]}" \
              --set-default NODE_USE_SYSTEM_CA 1 \
              --set-default NODE_USE_ENV_PROXY 1
          '';

          meta = {
            description = "CoDev, Internal LLM";
            homepage = "https://github.com/mnguyencuny/codev";
            license = lib.licenses.mit;
            mainProgram = "codevhub";
            platforms = lib.platforms.all;
          };
        })
      ];
    };
  };
}
