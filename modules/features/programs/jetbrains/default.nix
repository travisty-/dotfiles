{
  flake.modules.homeManager.jetbrains = {
    config,
    lib,
    pkgs,
    ...
  }: let
    inherit (lib) any attrValues concatLists mkEnableOption mkIf optional;
    cfg = config.internal.programs.jetbrains;
  in {
    options.internal.programs.jetbrains = {
      toolbox.enable = mkEnableOption "JetBrains Toolbox";
      datagrip.enable = mkEnableOption "JetBrains DataGrip";
      goland.enable = mkEnableOption "JetBrains GoLand";
      pycharm.enable = mkEnableOption "JetBrains PyCharm";
      rider.enable = mkEnableOption "JetBrains Rider";
      rustrover.enable = mkEnableOption "JetBrains RustRover";
    };

    config = let
      anyEnabled = any (x: x.enable) (attrValues cfg);
    in {
      home.packages = with pkgs;
        concatLists [
          (optional cfg.toolbox.enable jetbrains-toolbox)
          (optional cfg.datagrip.enable datagrip)
          (optional cfg.goland.enable goland)
          (optional cfg.pycharm.enable pycharm)
          (optional cfg.rider.enable rider)
          (optional cfg.rustrover.enable rust-rover)
        ];

      home.file.".ideavimrc" = mkIf anyEnabled {
        source = ./.ideavimrc;
      };

      internal.persistence = {
        home.directories = mkIf anyEnabled [
          ".cache/JetBrains"
          ".config/JetBrains"
          ".local/share/JetBrains"
          ".java/.userPrefs"
        ];
      };
    };
  };
}
