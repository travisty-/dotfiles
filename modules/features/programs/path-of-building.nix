{
  flake.modules.homeManager.path-of-building = {pkgs, ...}: {
    home.packages = with pkgs; [
      rusty-path-of-building
    ];

    internal.persistence = {
      home.directories = [
        ".local/share/RustyPathOfBuilding1"
        ".local/share/RustyPathOfBuilding2"
      ];
    };
  };
}
