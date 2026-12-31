{
  flake.modules.homeManager.proxyman = {
    config,
    pkgs,
    ...
  }: {
    home.packages = with pkgs; [
      proxyman
    ];

    programs.firefox.policies.Certificates.Install = [
      "${config.xdg.configHome}/Proxyman/certificate/certs/ca.pem"
    ];

    internal.persistence = {
      home.directories = [
        ".config/Proxyman"
      ];
    };
  };
}
