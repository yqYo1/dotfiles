{
  username,
  homeDirectory,
  pkgs,
  ...
}:

{
  imports = [
    ./apps
    ./base
    ./agent-skills
  ];

  home.username = username;
  home.homeDirectory = homeDirectory;
  home.stateVersion = "26.11";
  news.display = "silent";

  home.packages = with pkgs; [
    actionlint
    actions-languageserver
    aicommit2
    arduino-language-server
    astro-language-server
    basedpyright
    bash
    bash-language-server
    bat
    bottom
    bun
    chezmoi
    clang
    clang-tools
    comma
    deno
    direnv
    dockerfile-language-server
    efm-langserver
    emacs
    eza
    fd
    fzf
    gh
    ghq
    git
    git-wt
    jq
    lua-language-server
    neovim
    nh
    nil
    nix-search-cli
    nixd
    nixfmt
    nodejs-slim
    openssh
    osc
    powershell
    powershell-editor-services
    pyright
    ripgrep
    ruff
    rust-analyzer
    sheldon
    starship
    stylua
    tombi
    tree-sitter
    ty
    typescript-language-server
    uv
    vim
    vscode-langservers-extracted
    vue-language-server
    yaml-language-server
    zoxide
    zsh

    llm-agents.antigravity-cli
    llm-agents.ccusage
    llm-agents.claude-code
    # llm-agents.codex
    # llm-agents.dsh
    llm-agents.omp
    llm-agents.opencode2
    llm-agents.pi
    llm-agents.orca
  ];

  programs.home-manager.enable = true;
}
