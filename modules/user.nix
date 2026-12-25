{
  config,
  lib,
  pkgs,
  inputs,
  system,
  hostName,
  ...
}:

with lib;

let
  cfg = config.user;
  flakeDir = escapeShellArg config.nixConf.flakeDir;
  rebuild = "sudo nixos-rebuild switch --flake ${escapeShellArg "${config.nixConf.flakeDir}#${hostName}"}";
in
{
  options.user = {
    enable = mkEnableOption "Enable default software development user.";

    username = mkOption {
      type = types.str;
      default = null;
      description = ''
        Set the username for the system user 
      '';
    };

    description = mkOption {
      type = types.str;
      default = null;
      description = ''
        Set the user description for the system user.
      '';
    };

    extraGroups = mkOption {
      type = types.listOf types.str;
      default = [
        "networkmanager"
        "wheel"
        "dialout"
        "podman"
        "libvirtd"
        "plugdev"
        "uucp"
        "wireshark"
      ];
      description = "Extra groups to add the user to.";
    };

    homeConfig = mkOption {
      type = types.attrs;
      default = { };
      description = "Extra home-manager configuration for this user.";
    };

    zshTheme = mkOption {
      type = types.str;
      default = "amuse";
      description = "Which zsh theme to use, defaults to amuse.";
    };

    claudeAccounts = mkOption {
      type = types.bool;
      default = false;
      description = ''
        Separate work and personal Claude Code accounts (~/.claude-work, ~/.claude-personal)
        with the `claude-account` switcher. When off, Claude Code uses plain ~/.claude.
      '';
    };
  };

  config = mkIf cfg.enable {

    # Share the system nixpkgs (overlays such as pkgs.unstable, allowUnfree) with home-manager.
    home-manager.useGlobalPkgs = true;

    home-manager.extraSpecialArgs = {
      inherit inputs;
    };

    users.users.${cfg.username} = {
      isNormalUser = true;
      extraGroups = cfg.extraGroups;
      shell = pkgs.zsh;
      createHome = true;
      description = cfg.description;
    };

    # We also need to enable zsh here because it is needed for the users config above.
    programs.zsh.enable = true;

    # Hook in the Home Manager config for this user
    home-manager.users.${cfg.username} =
      {
        config,
        pkgs,
        inputs,
        ...
      }:
      {
        imports = [
          inputs.open-bamboo-networking.homeManagerModules.default
          ./home/claude-accounts.nix
        ];
        config = mkMerge [
          {
            services.podman.enable = true;

            services.podman.volumes = {
              # With claudeAccounts, ~/.claude links to the active Claude account, so
              # containers get whichever account was active when they started.
              claude-config = {
                autoStart = true;
                device = "/home/${cfg.username}/.claude";
                extraConfig.Volume = {
                  Type = "none";
                  Options = "bind";
                };
              };
              codex-config = {
                autoStart = true;
                device = "/home/${cfg.username}/.codex";
                extraConfig.Volume = {
                  Type = "none";
                  Options = "bind";
                };
              };
            };

            # The bind volume needs ~/.codex to exist before codex has run once.
            systemd.user.tmpfiles.rules = [ "d %h/.codex 0700 - - -" ];

            # Hint for using wayland instead of X
            home.sessionVariables.NIXOS_OZONE_WL = "1";

            # pipx installs here; replaces the line pipx wrote into ~/.zprofile, which
            # home-manager now manages.
            home.sessionPath = [ "$HOME/.local/bin" ];

            # Copy wallpaper to user location
            home.file."/home/${cfg.username}/wallpapers/bg.jpg".source = ../wallpapers/wallpaper.jpg;

            # Set the wallpaper for gnome
            dconf.settings = {
              "org/gnome/desktop/background" = {
                picture-uri-dark = "file:///home/${cfg.username}/wallpapers/bg.jpg";
              };
            };

            programs.firefox = {
              enable = true;
              policies = {
                BlockAboutConfig = false;
                DefaultDownloadDirectory = "\${home}/Downloads";
                ExtensionSettings = {
                  "uBlock0@raymondhill.net" = {
                    default_area = "menupanel";
                    install_url = "https://addons.mozilla.org/firefox/downloads/latest/ublock-origin/latest.xpi";
                    installation_mode = "force_installed";
                    private_browsing = true;
                  };
                };
              };
            };

            home.packages = with pkgs; [
              # For docker/podman compose files.
              podman-compose

              # GUI applications
              orca-slicer
              freecad-wayland
              kicad
              gimp
              calibre
              teams-for-linux
              libreoffice
              openscad

              # Windows compatibility
              wineWow64Packages.stable
              winetricks

              # CLI tools
              jq
              minicom
              nixfmt

              # Nerd font for zsh
              nerd-fonts.adwaita-mono
            ];

            # Some sane default zsh configuration with some usefull aliases
            programs.zsh = {
              enable = true;
              enableCompletion = true;
              autosuggestion.enable = true;

              shellAliases = {
                ll = "ls -l";

                # Rebuild the current host from the flake checkout (works from any directory).
                update = rebuild;

                # Update flake inputs, then rebuild.
                system-upgrade = "nix flake update --flake ${flakeDir} && ${rebuild}";

                # Keep the last 5 generations of every profile and collect garbage; `system-clean 3` keeps 3.
                # See modules/system/nix-gc-comprehensive.nix.
                system-clean = "sudo nix-comprehensive-gc";

                # Update only the unstable nixpkgs input (used for claude-code and codex), then rebuild.
                nix-bump-unstable = "nix flake update nixpkgs-unstable --flake ${flakeDir} && ${rebuild}";
              };

              history = {
                size = 2000;
                saveNoDups = true;
              };

              oh-my-zsh = {
                enable = true;
                plugins = [ "git" ];
                theme = cfg.zshTheme;
              };
            };

            # Configure git how I like it.
            programs.git = {
              enable = true;
              package = pkgs.gitFull;
              lfs.enable = true;
              settings = {
                user = {
                  name = "Tom Sievers";
                  email = "t.sievers@hanskamp.com";
                };
                # When pulling do a merge instead of fast forward or rebase.
                pull.rebase = "false";
                # Set default branch name to master
                init.defaultBranch = "master";
                # Make sure that crlf is properly converted.
                core.autocrlf = "input";
                # Setup the credential helper to store in the gnome keyring.
                credential.helper = "libsecret";
              };
            };

            # Setup vscode with some basic extensions to allow most development to occur in dev containers.
            programs.vscode = {
              enable = true;
              profiles.default = {
                enableExtensionUpdateCheck = true;
                enableUpdateCheck = true;
                userSettings = {
                  "editor.formatOnSave" = true;
                  "terminal.integrated.defaultProfile.linux" = "zsh";
                  "git.confirmSync" = false;
                  "dev.containers.dockerComposePath" = "podman-compose";
                  "dev.containers.dockerPath" = "podman";
                  "git.suggestSmartCommit" = false;
                  "docker.extension.enableComposeLanguageServer" = false;
                  "zig.zls.enabled" = "on";
                  "explorer.confirmDragAndDrop" = false;
                  "claudeCode.claudeProcessWrapper" = getExe config.programs.claude-code.finalPackage;
                };
                extensions = with pkgs.vscode-extensions; [
                  ms-python.python
                  github.copilot
                  jnoortheen.nix-ide
                  docker.docker
                  ms-azuretools.vscode-containers
                  ms-vscode-remote.remote-containers
                  mhutchie.git-graph
                  anthropic.claude-code
                ];
              };
            };

            # Claude Code with Konnect (KiCad MCP server) baked into its wrapper. Konnect drives
            # KiCad through its IPC API; enable it in KiCad under Preferences > Plugins.
            # The server is passed with --mcp-config instead of mcpServers so its tools are named
            # mcp__konnect__*, which Konnect's bundled agents and hooks match on. The `=` form
            # keeps the variadic flag from swallowing subcommands like `claude mcp list`.
            programs.claude-code = {
              enable = true;
              package = pkgs.symlinkJoin {
                # The version lets home-manager pick its version-gated plugin handling.
                name = "claude-code-konnect-${pkgs.unstable.claude-code.version}";
                inherit (pkgs.unstable.claude-code) version;
                paths = [ pkgs.unstable.claude-code ];
                nativeBuildInputs = [ pkgs.makeWrapper ];
                # With claudeAccounts, also picks the account's config dir (see below).
                postBuild = ''
                  wrapProgram $out/bin/claude \
                    ${optionalString cfg.claudeAccounts (escapeShellArgs config.programs.claude-accounts.wrapperArgs)} \
                    --add-flags "--mcp-config=${pkgs.konnect-claude}/mcp.json"
                '';
                inherit (pkgs.unstable.claude-code) meta;
              };
            };

            # Separate work and personal Claude logins (~/.claude-work, ~/.claude-personal).
            # `claude-account` lists/switches, `claude-work`/`claude-personal` run one session
            # on a given account. See modules/home/claude-accounts.nix. Only on hosts that
            # set user.claudeAccounts.
            programs.claude-accounts = mkIf cfg.claudeAccounts {
              enable = true;
              accounts = [
                "work"
                "personal"
              ];
              default = "work";
              # Konnect's skills, agents and hooks plugin in every account. Linked file by file
              # so other entries stay untouched; the plugin as one directory link, like
              # programs.claude-code.plugins does.
              files = {
                "skills" = {
                  source = "${pkgs.konnect-claude}/skills";
                  recursive = true;
                };
                "agents" = {
                  source = "${pkgs.konnect-claude}/agents";
                  recursive = true;
                };
                "skills/konnect-hooks".source = "${pkgs.konnect-claude}/plugin";
              };
            };

            # OpenAI Codex CLI as a secondary agent, from unstable for recent releases.
            programs.codex = {
              enable = true;
              package = pkgs.unstable.codex;
            };

            home.file = {
              # Marker `konnect init` writes; Konnect reports its guidance as not installed without it.
              ".konnect/.installed-claude".text = pkgs.konnect.version;
            };

            programs.open-bamboo-networking = {
              enable = true;
              target = "orca-slicer";
            };

            home.stateVersion = "26.05"; # or your system version
          }
          # Without claudeAccounts: Konnect's skills, agents and hooks plugin in plain ~/.claude
          # (with it, programs.claude-accounts.files puts them in every account dir).
          (mkIf (!cfg.claudeAccounts) {
            programs.claude-code.plugins.konnect-hooks = "${pkgs.konnect-claude}/plugin";
            # Linked file by file so other entries stay untouched.
            home.file = {
              ".claude/skills" = {
                source = "${pkgs.konnect-claude}/skills";
                recursive = true;
              };
              ".claude/agents" = {
                source = "${pkgs.konnect-claude}/agents";
                recursive = true;
              };
            };
          })
          cfg.homeConfig
        ];
      };
  };
}
