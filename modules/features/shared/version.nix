{
  # https://nixos.org/manual/nixos/stable/options#opt-system.stateVersion
  # https://nix-community.github.io/home-manager/options.xhtml#opt-home.stateVersion
  flake.modules.homeManager.base.home.stateVersion = "27.05";
  flake.modules.nixos.base.system.stateVersion = "27.05";
}
