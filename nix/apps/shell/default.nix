{
  config,
  lib,
  pkgs,
  dotfiles,
  ...
}:

let
  localZshEnv = "${config.home.homeDirectory}/.zshenv.local";
  localZshRc = "${config.home.homeDirectory}/.zshrc.local";
  zshCompletionDir = "${config.xdg.dataHome}/zsh/site-functions";
in
{
  imports = [ ./completions.nix ];

  home.sessionPath = [
    "$HOME/.local/bin"
  ];

  home.sessionVariables = {
    EDITOR = "nvim";
    VISUAL = "nvim";
  };

  home.shellAliases = {
    ".." = "cd ../";
    "..." = "cd ../../";
    cat = "bat --paging=never --style=grid";
    clip = "osc copy";
    cls = "clear";
    d = ''cd "$(ghq list --full-path --exact yqYo1/dotfiles)"'';
    em = "emacs -nw";
    gp = "git pull";
    lg = "lazygit";
    ll = "eza -alhF --git --git-repos";
    ls = "eza -F";
    lt = "eza -T";
    vi = "nvim";
  };

  programs.bash = {
    enable = true;
  };

  programs.zsh = {
    enable = true;
    autocd = false;
    enableCompletion = false;
    dotDir = "${config.xdg.configHome}/zsh";

    plugins = [
      {
        name = "fast-syntax-highlighting";
        src = "${pkgs.zsh-fast-syntax-highlighting}/share/zsh/plugins/fast-syntax-highlighting";
        file = "fast-syntax-highlighting.plugin.zsh";
      }
      # {
      #   name = "zeno";
      #   src = pkgs.fetchFromGitHub {
      #     owner = "yuki-yano";
      #     repo = "zeno.zsh";
      #     rev = "d57a389";
      #     hash = "sha256-1vqSLW78/jSEWJB0Ui7Mm4frRpnS8qrfEtnnyd+eX2o=";
      #   };
      #   file = "zeno.zsh";
      # }
      {
        name = "powerlevel10k";
        src = pkgs.zsh-powerlevel10k;
        file = "share/zsh-powerlevel10k/powerlevel10k.zsh-theme";
      }
      {
        name = "powerlevel10k-config";
        src = lib.cleanSource "${dotfiles}/zsh";
        file = "p10k.zsh";
      }
      {
        name = "zsh-autocomplete";
        # src = "${pkgs.zsh-autocomplete}/share/zsh-autocomplete";
        src = pkgs.fetchFromGitHub {
          owner = "marlonrichert";
          repo = "zsh-autocomplete";
          rev = "bbba73ebdc7c01323e09d4d518e51e2d6847ccc2";
          sha256 = "sha256-998rYEyYD67XleSDbqvnQptRrGuG2N2AgFvTpFWvoV8=";
        };
        file = "zsh-autocomplete.plugin.zsh";
      }
    ];

    history = {
      append = true;
      saveNoDups = true;
      save = 1000000;
    };

    setOptions = [
      "hist_find_no_dups"
      "hist_ignore_all_dups"
      "hist_ignore_space"
      "hist_reduce_blanks"
      "hist_verify"
      "no_auto_pushd"
      "no_beep"
      "share_history"
    ];

    envExtra = ''
      skip_global_compinit=1
      gh_token_temp="$(env -u GH_TOKEN -u GITHUB_TOKEN gh auth token 2>/dev/null || true)"
      if [ -n "$gh_token_temp" ]; then
        export GH_TOKEN="$gh_token_temp"
        export GITHUB_TOKEN="$gh_token_temp"
      fi
      unset gh_token_temp
      [[ -r "${localZshEnv}" ]] && source "${localZshEnv}"
    '';

    initContent = lib.mkMerge [
      (lib.mkOrder 550 ''
        typeset -U fpath
        fpath=(
          "${zshCompletionDir}"
          "${config.home.profileDirectory}/share/zsh/site-functions"
          "${config.home.profileDirectory}/share/zsh/$ZSH_VERSION/functions"
          "${config.home.profileDirectory}/share/zsh/vendor-completions"
          /usr/local/share/zsh/site-functions
          /usr/local/share/zsh/vendor-completions
          /usr/share/zsh/site-functions
          /usr/share/zsh/vendor-completions
          /usr/share/zsh/vendor-functions
          $fpath
        )
      '')
      (lib.mkOrder 1000 ''
        zmodload -i zsh/complist

        # zstyle ':autocomplete::compinit' arguments -C
        zstyle ':autocomplete::compinit' arguments -i

        zstyle ':autocomplete:*' widget-style list-choices
        zstyle ':autocomplete:*' min-input 1
        zstyle ':autocomplete:*' delay 0.0
        zstyle -e ':autocomplete:*:*' list-lines 'reply=( $(( LINES / 4 )) )'

        bindkey '^I' menu-select
        [[ -n "''${terminfo[kcbt]-}" ]] && bindkey "''${terminfo[kcbt]}" reverse-menu-complete
        bindkey -M menuselect '^I' menu-complete
        [[ -n "''${terminfo[kcbt]-}" ]] && bindkey -M menuselect "''${terminfo[kcbt]}" reverse-menu-complete

        bindkey '^N' menu-select
        bindkey '^P' reverse-menu-complete

        bindkey -M menuselect '^N' menu-complete
        bindkey -M menuselect '^P' reverse-menu-complete

        fast-theme -q XDG:catppuccin-${config.catppuccin.flavor}

        if [[ -n $ZENO_LOADED ]]; then
          bindkey '^x^i' zeno-completion
          bindkey '^r'   zeno-history-selection
        fi

        zshaddhistory() {
          [[ "$?" == 0 ]]
        }

        [[ -r "${localZshRc}" ]] && source "${localZshRc}"
      '')
    ];

    sessionVariables = {
      ZENO_HOME = "${config.home.homeDirectory}/.config/zeno";
      ZENO_ENABLE_SOCK = 1;
      ZENO_DISABLE_EXECUTE_CACHE_COMMAND = 1;
      POWERLEVEL9K_DISABLE_CONFIGURATION_WIZARD = true;
    };

    siteFunctions = {
      frepo = ''
        local repo_dir=$(ghq list --full-path | fzf --preview "bat --color=always --style=header,grid --line-range :80 {}/README.*")
        if [ -n "$repo_dir" ]; then
          cd -- $repo_dir
        fi
      '';
    };
  };

  home.activation.ensureLocalZshFiles = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    run mkdir -p "${config.home.homeDirectory}"

    if [ ! -e "${localZshEnv}" ]; then
      run install -m 600 /dev/null "${localZshEnv}"
    fi

    if [ ! -e "${localZshRc}" ]; then
      run install -m 600 /dev/null "${localZshRc}"
    fi

    if ! grep -q "export LITELLM_API_KEY" "${localZshEnv}"; then
      echo "export LITELLM_API_KEY=\"input_LITELLM_API_KEY_here\"" >> "${localZshEnv}"
    fi
    if ! grep -q "export HF_TOKEN" "${localZshEnv}"; then
      echo "export HF_TOKEN=\"input_HF_TOKEN_here\"" >> "${localZshEnv}"
    fi
  '';
}
