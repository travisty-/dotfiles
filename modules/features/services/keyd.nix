{
  flake.modules.homeManager.keyd = {
    lib,
    pkgs,
    ...
  }: {
    xdg.configFile."keyd/app.conf".text = ''
      [steam-app-*]
      space = space
    '';

    systemd.user.services.keyd-application-mapper = {
      Unit = {
        Description = "keyd-application-mapper";
        After = ["graphical-session.target"];
        PartOf = ["graphical-session.target"];
      };
      Service = {
        ExecStart = lib.getExe' pkgs.keyd "keyd-application-mapper";
        Restart = "on-failure";
      };
      Install.WantedBy = ["graphical-session.target"];
    };
  };

  flake.modules.nixos.keyd = {
    config,
    pkgs,
    ...
  }: let
    inherit (config.meta.user) username;
  in {
    services.keyd = {
      enable = true;
      keyboards.hhkb = {
        ids = ["04fe:0020"];
        settings = {
          main = {
            leftalt = "layer(meta)";
            leftmeta = "layer(alt)";
            rightalt = "layer(meta)";
            rightmeta = "layer(altgr)";
            space = "lettermod(navigation, space, 150, 200)";
          };
          meta = {
            space = "M-space";
          };
          navigation = {
            h = "left";
            j = "down";
            k = "up";
            l = "right";
          };
          "control+alt" = {};
        };
      };
    };

    environment.systemPackages = with pkgs; [keyd];

    # https://github.com/NixOS/nixpkgs/issues/290161
    # https://github.com/NixOS/nixpkgs/pull/574591
    systemd.services.keyd.serviceConfig.CapabilityBoundingSet = ["CAP_SETGID"];

    users = {
      groups.keyd = {};
      users.${username} = {
        extraGroups = ["keyd"];
      };
    };
  };
}
