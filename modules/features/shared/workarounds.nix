# Temporary workarounds for upstream Nixpkgs issues. Each entry should link
# its tracking issue and be removed when the issue is closed upstream.
{inputs, ...}: {
  flake.modules.homeManager.base = {pkgs, ...}: let
    inherit (inputs.nixpkgs.legacyPackages.${pkgs.stdenv.hostPlatform.system}) jetbrains;
  in {
    nixpkgs.config.permittedInsecurePackages = [
      "rider-2026.2.4" # https://github.com/NixOS/nixpkgs/issues/590447
    ];

    assertions = [
      {
        # https://github.com/NixOS/nixpkgs/issues/590447
        assertion = jetbrains.rider.version == "2026.2.4";
        message = "rider is now ${jetbrains.rider.version} (permitted as insecure at 2026.2.4)";
      }
    ];
  };

  flake.modules.nixos.base.nixpkgs.overlays = [];
}
