{inputs, ...}: {
  flake.modules.homeManager.vein = {
    lib,
    pkgs,
    ...
  }: let
    inherit (inputs.vein.packages.${pkgs.stdenv.hostPlatform.system}) vein;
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

    programs.niri.settings.binds =
      {
        "XF86Launch6" = "price-check"; # F15
        "XF86Launch7" = "price-check-locked"; # F16
        "XF86Launch8" = "settings"; # F17
        "XF86Launch9" = "item-search"; # F18
      }
      |> lib.mapAttrs (_: trigger: {
        action.spawn = [(lib.getExe vein) "trigger" trigger];
        repeat = false;
      });

    xdg.configFile."keyd/app.conf".text = ''
      [steam-app-2694490]
      control.d = f15
      control+alt.d = f16
      control+alt.s = f17
      control.space = f18
    '';
  };

  flake.modules.nixos.vein = {
    nix.settings = {
      extra-substituters = ["https://luxus.cachix.org"];
      extra-trusted-public-keys = ["luxus.cachix.org-1:eW/nJy5bZow2D3wf59qy7a9mfiZNjshIK/BozwgIlLU="];
    };
  };
}
