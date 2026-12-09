{inputs, ...}: {
  flake.modules.homeManager.base = {
    config,
    lib,
    ...
  }: let
    inherit (config.meta.user) ageKeyCommand;
  in {
    imports = [inputs.sops-nix.homeManagerModules.sops];
    home.sessionVariables.SOPS_AGE_KEY_CMD = ageKeyCommand;

    sops = {
      defaultSopsFile = ../../../secrets/secrets.enc.yaml;
      environment.PATH = lib.mkForce "/run/wrappers/bin"; # op read
      environment.SOPS_AGE_KEY_CMD = ageKeyCommand;
    };

    # Upstream defines the unit only while sops.secrets is non-empty.
    systemd.user.services.sops-nix = lib.mkIf (config.sops.secrets != {}) {
      Service = {
        Restart = "on-failure";
        RestartSec = "1min";
      };
    };
  };

  flake.modules.nixos.base = {
    config,
    lib,
    ...
  }: {
    imports = [inputs.sops-nix.nixosModules.sops];

    sops = {
      # System activation runs in initrd before persisted paths are mounted, so the key is read from its persistent path.
      age.keyFile = lib.optionalString (config.preservation.enable or false) "/persist" + "/var/lib/sops-nix/age.key";
      age.sshKeyPaths = [];
      defaultSopsFile = ../../../secrets/secrets.enc.yaml;
      gnupg.sshKeyPaths = [];
    };
  };
}
