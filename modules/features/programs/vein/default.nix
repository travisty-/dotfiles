{inputs, ...}: {
  flake.modules.homeManager.vein = {
    config,
    lib,
    pkgs,
    ...
  }: let
    inherit (inputs.vein.packages.${pkgs.stdenv.hostPlatform.system}) vein;

    hotkeys =
      pkgs.runCommandCC "vein-hotkeys" {
        buildInputs = [pkgs.wayland];
        nativeBuildInputs = [pkgs.wayland-scanner];
        meta.mainProgram = "vein-hotkeys";
      } ''
        for protocol in \
          ${config.programs.niri.package.src}/resources/xx-hotkey-v1.xml \
          ${pkgs.wlr-protocols}/share/wlr-protocols/unstable/wlr-foreign-toplevel-management-unstable-v1.xml
        do
          name=$(basename "$protocol" .xml)
          wayland-scanner client-header "$protocol" "$name-client-protocol.h"
          wayland-scanner private-code "$protocol" "$name-protocol.c"
        done

        mkdir --parents $out/bin
        $CC -O2 -Wall -Wextra -Wshadow -Wconversion -Wno-unused-parameter -Werror -I. -o $out/bin/vein-hotkeys ${./hotkeys.c} *-protocol.c -lwayland-client
      '';
  in {
    assertions = [
      {
        # https://github.com/NixOS/nix/issues/9980
        assertion = lib.versionOlder pkgs.nix.version "2.37";
        message = "nix is now version ${pkgs.nix.version} (github:luxus/vein)";
      }
    ];

    # Keeps the locked source through garbage collection.
    home.extraDependencies = [inputs.vein];
    home.packages = [vein];

    internal.persistence = {
      home.directories = [
        ".config/vein"
        ".local/state/vein"
      ];
    };

    systemd.user.services.vein-hotkeys = {
      Unit = {
        Description = "vein-hotkeys";
        After = ["graphical-session.target"];
        PartOf = ["graphical-session.target"];
      };
      Service = {
        ExecStart = lib.getExe hotkeys;
        Restart = "on-failure";
      };
      Install.WantedBy = ["graphical-session.target"];
    };
  };

  flake.modules.nixos.vein = {
    nix.settings = {
      extra-substituters = ["https://luxus.cachix.org"];
      extra-trusted-public-keys = ["luxus.cachix.org-1:eW/nJy5bZow2D3wf59qy7a9mfiZNjshIK/BozwgIlLU="];
    };
  };
}
