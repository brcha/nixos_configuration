{ pkgs, misc, lib, config, ... }:

{
  config = lib.mkIf config.my.dev.python {
    home.packages = with pkgs; [
      # Python
      (python3.withPackages (ps:
        with ps; [
          pip
          yamllint
          # Interactive Python
          ipython
          # Formatter
          autopep8
          # Language server
          python-lsp-server
          # For MCP servers started with the home python, such as Claude Code plugins;
          # they use the v1 server API
          mcp_1
        ]))
      # Package manager; uvx runs Python tools on demand, like npx
      uv
      #    tensorman # Excellent utility to run tensorflow through docker easily
    ];
  };
}
