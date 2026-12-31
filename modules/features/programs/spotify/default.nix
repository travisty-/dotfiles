{
  flake.modules.homeManager.spotify = {pkgs, ...}: {
    assertions = [
      {
        assertion = pkgs.spotify.version == "1.2.95.453.g0eeebbed";
        message = "spotify is now version ${pkgs.spotify.version} (peek.override.js was written for 1.2.95.453.g0eeebbed)";
      }
    ];

    nixpkgs.overlays = [
      (_: prev: {
        spotify = prev.spotify.overrideAttrs (prevAttrs: {
          nativeBuildInputs = prevAttrs.nativeBuildInputs ++ [prev.zip prev.unzip];
          postInstall = ''
            unzip $out/share/spotify/Apps/xpui.spa index.html
            substituteInPlace index.html --replace-fail "</body>" '<script defer="defer" src="/peek.override.js"></script></body>'
            cp ${./peek.override.js} peek.override.js
            touch --date=@$SOURCE_DATE_EPOCH index.html peek.override.js
            zip -X $out/share/spotify/Apps/xpui.spa index.html peek.override.js
          '';
        });
      })
    ];

    home.packages = with pkgs; [
      spotify
    ];

    internal.persistence = {
      home.directories = [
        ".cache/spotify"
        ".config/spotify"
      ];
    };
  };

  flake.modules.nixos.spotify = {
    # Allow syncing local tracks with mobile devices in the same network.
    networking.firewall.allowedTCPPorts = [57621];

    # Allow discovery of Google Cast devices (and possibly
    # other Spotify Connect devices) in the same network.
    networking.firewall.allowedUDPPorts = [5353];
  };
}
