{
  flake.modules.nixos.openrgb = {
    lib,
    pkgs,
    ...
  }: {
    services.hardware.openrgb.enable = true;
    services.hardware.openrgb.package = pkgs.openrgb-with-all-plugins;

    systemd.services.openrgb.wantedBy = lib.mkForce [];

    internal.persistence = {
      home.directories = [
        ".config/OpenRGB"
      ];
      root.directories = [
        "/var/lib/OpenRGB"
      ];
    };
  };
}
