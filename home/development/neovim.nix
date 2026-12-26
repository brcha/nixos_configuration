{ config, pkgs, lib, ... }:
{
  config = lib.mkIf config.my.dev.neovim {
    programs.neovim = {
      enable = true;
      defaultEditor = true;
      # code-stats-vim needs the Python 3 provider; no plugin uses Ruby
      withPython3 = true;
      withRuby = false;

      # AstroNvim fetches its plugins at runtime through lazy.nvim, so none are listed here.
      # The SOPS key must be sourced before the bootstrap so code-stats-vim can read it.
      initLua = ''
        vim.cmd.source "${config.sops.secrets.codestats-key-neovim.path}"
      '' + builtins.readFile ./nvim/init.lua;
    };

    xdg.configFile."nvim/lua".source = ./nvim/lua;

    home.packages = with pkgs; [
      # nvim-treesitter needs the CLI; providing it here keeps Mason from fetching it
      tree-sitter

      # Language servers without a language module of their own
      unstable.bash-language-server
      unstable.docker-compose-language-service
      unstable.dockerfile-language-server
      # Not from unstable: its build needs zig 0.14, which clang 23 does not compile on macOS
      glsl_analyzer
      unstable.lemminx
      unstable.lua-language-server
      unstable.nil
      unstable.sqls
      unstable.taplo
      unstable.vim-language-server
      unstable.yaml-language-server
    ];
  };
}
