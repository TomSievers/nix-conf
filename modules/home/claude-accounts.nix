# Multiple Claude Code accounts (e.g. work and personal), each with its own config dir
# ~/.claude-<name> holding its login, settings, project history and memory.
#
# - `claude` picks the account from $CLAUDE_ACCOUNT, otherwise the active one, and pins the
#   session to it via CLAUDE_CONFIG_DIR, so switching never affects running sessions.
# - The active account is wherever ~/.claude points: ~/.claude -> ~/.claude-<name> and
#   ~/.claude.json -> ~/.claude-<name>/.claude.json. Tools that ignore CLAUDE_CONFIG_DIR
#   (devcontainers mounting ~/.claude and ~/.claude.json) follow the switch too.
# - `claude-account` lists, switches (`use <name>`) and does the one-time `migrate` that
#   copies the existing ~/.claude state into every account.
{
  config,
  lib,
  pkgs,
  ...
}:

with lib;

let
  cfg = config.programs.claude-accounts;

  switcher = pkgs.writeShellApplication {
    name = "claude-account";
    runtimeInputs = with pkgs; [
      coreutils
      jq
      rsync
      procps
    ];
    text = ''
      accounts=(${escapeShellArgs cfg.accounts})
      default_account=${escapeShellArg cfg.default}

      dir_of() { printf '%s/.claude-%s\n' "$HOME" "$1"; }

      known() {
        local a
        for a in "''${accounts[@]}"; do [[ $a == "$1" ]] && return 0; done
        return 1
      }

      require_known() {
        known "$1" || { echo "claude-account: unknown account '$1' (known: ''${accounts[*]})" >&2; exit 1; }
      }

      # Name of the account ~/.claude points at, or nothing before migration.
      active() {
        [[ -L $HOME/.claude ]] || return 1
        local target
        target=$(readlink "$HOME/.claude")
        target=''${target%/}
        printf '%s\n' "''${target##*/.claude-}"
      }

      email_of() {
        jq -r '.oauthAccount.emailAddress // "not logged in"' "$(dir_of "$1")/.claude.json" 2>/dev/null \
          || echo "not logged in"
      }

      cmd_list() {
        local cur a mark
        cur=$(active || true)
        for a in "''${accounts[@]}"; do
          mark=" "; [[ $a == "$cur" ]] && mark="*"
          printf '%s %-10s %s\n' "$mark" "$a" "$(email_of "$a")"
        done
        [[ -n $cur ]] || echo "(not migrated yet: run 'claude-account migrate')"
      }

      cmd_use() {
        local name=''${1:?usage: claude-account use <account>} dir
        require_known "$name"
        [[ -L $HOME/.claude ]] || { echo "claude-account: ~/.claude is not a link yet; run 'claude-account migrate' first" >&2; exit 1; }
        dir=$(dir_of "$name")
        mkdir -p "$dir"
        [[ -e $dir/.claude.json ]] || echo '{}' > "$dir/.claude.json"
        ln -sfn "$dir" "$HOME/.claude"
        ln -sfn "$dir/.claude.json" "$HOME/.claude.json"
        echo "Active Claude account: $name ($(email_of "$name")). Running sessions keep their account."
      }

      # Printed for the claude wrapper: the config dir to use, nothing if none applies.
      cmd_dir() {
        local name=''${CLAUDE_ACCOUNT:-}
        if [[ -n $name ]]; then
          require_known "$name"
        else
          name=$(active) || return 0
        fi
        dir_of "$name"
      }

      cmd_migrate() {
        local legacy=$HOME/.claude legacy_json=$HOME/.claude.json
        local backup a dir
        backup=$HOME/.claude.pre-accounts

        if [[ -L $legacy ]]; then echo "Already migrated (~/.claude is a link)."; exit 0; fi
        [[ -d $legacy ]] || { echo "claude-account: no ~/.claude to migrate" >&2; exit 1; }
        if [[ -n ''${CLAUDECODE:-} ]] || pgrep -f '/bin/\.claude-wrapped' >/dev/null; then
          echo "claude-account: quit every Claude Code session (CLI and VS Code) and run this from a plain terminal." >&2
          exit 1
        fi
        [[ -e $backup ]] && { echo "claude-account: $backup already exists" >&2; exit 1; }

        # Runtime state, locks and logs: never copied.
        local common_excludes=(
          --exclude=/.claude.json --exclude=/sessions/ --exclude=/session-env/
          --exclude=/shell-snapshots/ --exclude=/ide/ --exclude=/daemon/ --exclude='/daemon.*'
          --exclude=/debug/ --exclude=/telemetry/ --exclude=/child-logs/ --exclude=/bridge-spawn/
          --exclude=/.cc-writes/ --exclude=/backups/
          # Managed by home-manager in every account dir.
          --exclude=/agents/ --exclude='/skills/kicad-*' --exclude='/skills/konnect*'
        )
        # Tied to the logged-in account; only kept for the account that owns the login.
        local account_excludes=(
          --exclude=/.credentials.json --exclude='/policy-limits.json*' --exclude='/remote-settings.json*'
          --exclude=/skills/synced/ --exclude=/plugins/synced/
        )

        # The current login (in ~/.claude.json) belongs to one account; that one keeps the
        # credentials. The others log in again with /login.
        local owner_email owner=""
        owner_email=$(jq -r '.oauthAccount.emailAddress // empty' "$legacy_json" 2>/dev/null || true)
        echo "Current login: ''${owner_email:-none}"
        if [[ -n $owner_email ]]; then
          read -rp "Which account is $owner_email? [''${accounts[*]}] (default $default_account): " owner
          owner=''${owner:-$default_account}
          require_known "$owner"
        fi

        for a in "''${accounts[@]}"; do
          dir=$(dir_of "$a")
          mkdir -p "$dir"
          chmod 700 "$dir"
          echo "Copying ~/.claude -> $dir"
          if [[ $a == "$owner" ]]; then
            rsync -a "''${common_excludes[@]}" "$legacy/" "$dir/"
          else
            rsync -a "''${common_excludes[@]}" "''${account_excludes[@]}" "$legacy/" "$dir/"
          fi
        done

        # Global config: projects (trust, allowed tools, MCP) and user MCP servers go to every
        # account; login and account caches only to the owner. ~/.claude/.claude.json is left
        # over from an earlier CLAUDE_CONFIG_DIR=~/.claude run; its projects merge in too.
        # Read as files: the config easily exceeds the 128 KiB limit on one argument.
        # A missing file slurps to [], which `.[0] // {}` turns into an empty object.
        local base=/dev/null stale=/dev/null
        [[ -f $legacy_json ]] && base=$legacy_json
        [[ -f $legacy/.claude.json ]] && stale=$legacy/.claude.json
        # shellcheck disable=SC2016 # jq variables, not shell ones
        local load='($bf[0] // {}) as $b | ($sf[0] // {}) as $s'
        for a in "''${accounts[@]}"; do
          dir=$(dir_of "$a")
          if [[ $a == "$owner" ]]; then
            jq -n --slurpfile bf "$base" --slurpfile sf "$stale" \
              "$load"' | $b | .projects = (($s.projects // {}) * ($b.projects // {}))' > "$dir/.claude.json"
          else
            jq -n --slurpfile bf "$base" --slurpfile sf "$stale" "$load"' |
              def strip: with_entries(select(.key
                | test("^(oauthAccount|userID|knownAccounts|machineID)$|[Cc]ache|^passes|[Oo]rg|^grove|^remoteControl|^claudeAi|^penguin|^metrics")
                | not));
              # Settings from the stale config of another account win; its login is
              # stripped too, since the credentials are not there (/login again).
              ($b | strip)
              * (if ($s.oauthAccount.emailAddress // "") != ($b.oauthAccount.emailAddress // "") then ($s | strip) else {} end)
              | .projects = (($s.projects // {}) * ($b.projects // {}))
              | .mcpServers = (($b.mcpServers // {}) * ($s.mcpServers // {}))
            ' > "$dir/.claude.json"
          fi
          chmod 600 "$dir/.claude.json"
        done

        mkdir -p "$backup"
        mv "$legacy" "$backup/dot-claude"
        [[ -e $legacy_json ]] && mv "$legacy_json" "$backup/claude.json"
        echo "Old state moved to $backup (delete it once everything works)."

        # cmd_use only switches an existing link, so create it first.
        ln -sfn "$(dir_of "''${owner:-$default_account}")" "$HOME/.claude"
        cmd_use "''${owner:-$default_account}"
        cmd_list
      }

      case "''${1:-list}" in
        list | ls | status) cmd_list ;;
        use | switch) shift; cmd_use "$@" ;;
        dir) cmd_dir ;;
        migrate) cmd_migrate ;;
        *)
          cat >&2 <<EOF
      usage: claude-account [list]        show accounts, * marks the active one
             claude-account use <name>    make <name> the active account
             claude-account migrate       one-time: copy ~/.claude into every account
      Run one session on another account: CLAUDE_ACCOUNT=<name> claude
      Accounts: ''${accounts[*]}
      EOF
          exit 1
          ;;
      esac
    '';
  };

  # Sets CLAUDE_CONFIG_DIR for the session unless already set (e.g. inherited from a parent
  # session, which keeps nested claude runs on the same account).
  wrapperArgs = [
    "--run"
    ''if [ -z "''${CLAUDE_CONFIG_DIR:-}" ]; then _cdir=$(${getExe switcher} dir) || exit 1; [ -n "$_cdir" ] && export CLAUDE_CONFIG_DIR="$_cdir"; unset _cdir; fi''
  ];
in
{
  options.programs.claude-accounts = {
    enable = mkEnableOption "multiple Claude Code accounts with a switcher";

    accounts = mkOption {
      type = types.listOf (types.strMatching "[a-z0-9-]+");
      default = [
        "work"
        "personal"
      ];
      description = "Account names; each gets the config dir ~/.claude-<name>.";
    };

    default = mkOption {
      type = types.str;
      default = "work";
      description = "Account `claude-account migrate` assumes when asked.";
    };

    files = mkOption {
      type = types.attrsOf types.attrs;
      default = { };
      description = ''
        home.file entries placed in every account dir, keyed by path relative to it
        (use this instead of home.file.".claude/...").
      '';
    };

    wrapperArgs = mkOption {
      type = types.listOf types.str;
      readOnly = true;
      default = wrapperArgs;
      description = "makeWrapper arguments that make the claude binary pick the account.";
    };
  };

  config = mkIf cfg.enable {
    assertions = [
      {
        assertion = elem cfg.default cfg.accounts;
        message = "programs.claude-accounts.default must be one of programs.claude-accounts.accounts";
      }
    ];

    home.packages = [ switcher ];

    home.file = mkMerge (
      map (a: mapAttrs' (path: entry: nameValuePair ".claude-${a}/${path}" entry) cfg.files) cfg.accounts
    );

    programs.zsh.shellAliases = listToAttrs (
      map (a: nameValuePair "claude-${a}" "CLAUDE_ACCOUNT=${a} claude") cfg.accounts
    );
  };
}
