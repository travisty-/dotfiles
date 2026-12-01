{
  flake.modules.homeManager.hyperfine = {pkgs, ...}: {
    home.packages = with pkgs; [
      hyperfine
    ];
  };
}
