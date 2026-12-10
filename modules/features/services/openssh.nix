{
  flake.modules.homeManager.openssh = {
    programs.ssh = {
      enable = true;
      enableDefaultConfig = false;
    };

    internal.persistence = {
      home.directories = [
        {
          directory = ".ssh";
          mode = "0700";
        }
      ];
    };
  };

  flake.modules.nixos.openssh = {
    config,
    lib,
    ...
  }: {
    services.openssh = {
      enable = true;
      hostKeys = [
        {
          path = "/etc/ssh/ssh_host_mldsa44_ed25519_key";
          type = "mldsa44-ed25519";
        }
      ];
    };

    # Prevent the SSH server from auto-starting.
    systemd.services.sshd.wantedBy = lib.mkForce [];

    internal.persistence = {
      root.files =
        config.services.openssh.hostKeys
        |> lib.concatMap (key: [key.path "${key.path}.pub"])
        |> map (file: {
          inherit file;
          how = "symlink";
        });
    };
  };
}
