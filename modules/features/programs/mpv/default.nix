{
  flake.modules.homeManager.mpv = {
    lib,
    pkgs,
    ...
  }: let
    matchesAny = groups:
      groups
      |> map (group: ''filename:match("${group}")'')
      |> lib.concatStringsSep " or ";

    shaders = {
      artcnn = "${pkgs.mpv-shim-default-shaders}/share/mpv-shim-default-shaders/shaders/ArtCNN_C4F32.glsl";
      nnedi3 = pkgs.fetchurl {
        url = "https://raw.githubusercontent.com/bjin/mpv-prescalers/master/compute/nnedi3-nns128-win8x4.hook";
        hash = "sha256-9DvgfvQlDx7iRpUBMM0BUrndbiTlAH47cOE2cpDIl7A=";
      };
    };

    trackselect = pkgs.mpvScripts.buildLua {
      pname = "trackselect";
      version = "0-unstable-2023-08-01";
      src = pkgs.fetchFromGitHub {
        owner = "po5";
        repo = "trackselect";
        rev = "eed0627dff0906a7e594719e41055b23da599540";
        hash = "sha256-YtW2I6CuGfubZfgOBoSdlQ/YMQHi8FOKgzE4QhjSg38=";
      };
    };
  in {
    programs.mpv = {
      enable = true;
      defaultProfiles = ["high-quality"];

      bindings = {
        g = ''cycle-values glsl-shaders "~~/shaders/nnedi3-nns128-win8x4.hook" "~~/shaders/ArtCNN_C4F32.glsl" ""'';
        k = ''cycle-values sub-ass-override "force" "no"'';
      };

      config = {
        alang = "jpn,ja";
        slang = "eng,en,en-US,english-subs";
        msg-level = "playlistmanager=warn";

        screenshot-dir = "~/Pictures/mpv";
        screenshot-template = "%F-%p-%n";
        screenshot-format = "png";

        # https://github.com/mpv-player/mpv/issues/5624
        sub-ass-style-overrides = "kerning=yes";
        sub-ass-override = "no";

        sub-bold = true;
        sub-font = "Gandhi Sans";
        sub-font-size = 50;
        sub-fonts-dir = "${./fonts}";

        sub-color = "#FFFFFF";
        sub-back-color = "#A0000000";
        sub-outline-color = "#FF000000";
        sub-outline-size = 2.4;
        sub-shadow-offset = 0.75;

        sub-margin-y = 40;
        sub-scale-with-window = false;
        sub-use-margins = false;
      };

      profiles = {
        gui = {
          idle = "once";
          profile-cond = ''p["player-operation-mode"]=="pseudo-gui"'';
        };
        crunchyroll = {
          profile-restore = "copy";
          sub-ass-use-video-data = "aspect-ratio";
          profile-cond = matchesAny [
            "SubsPlease"
            "Erai%-raws"
            "HorribleSubs"
          ];
        };
        simulcast = {
          deband = true;
          profile-restore = "copy";
          profile-cond = matchesAny [
            "SubsPlease"
            "Erai%-raws"
            "Tsundere%-Raws"
            "%-VARYG"
            "HorribleSubs"
            "SubsPlus%+"
            "Yameii"
          ];
        };
      };

      # \q2: No word wrapping
      # \an7: Anchor top left
      # \fs20: Font size 20
      scriptOpts.playlistmanager = {
        style_ass_tags = ''{\q2\an7\fs20}'';
        text_padding_x = 30;
        text_padding_y = 25;
      };

      scripts = with pkgs.mpvScripts; [
        mpv-playlistmanager
        mpv-webm
        thumbfast
        thumbfast-vanilla-osc
        trackselect
      ];
    };

    # Linking these shaders into $XDG_CONFIG_HOME to keep their paths short.
    # Otherwise, mpv will display the full Nix store path when cycling.
    xdg.configFile = {
      "mpv/shaders/ArtCNN_C4F32.glsl".source = shaders.artcnn;
      "mpv/shaders/nnedi3-nns128-win8x4.hook".source = shaders.nnedi3;
    };
  };
}
