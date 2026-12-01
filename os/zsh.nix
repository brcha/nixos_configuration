{ options, ... }:

{
  programs.zsh = {
    enable = true;
    enableBashCompletion = true;
  }
  # NixOS and nix-darwin name these options differently
  // (if options.programs.zsh ? autosuggestions then {
    autosuggestions.enable = true;
    syntaxHighlighting.enable = true;
  } else {
    enableAutosuggestions = true;
    enableSyntaxHighlighting = true;
  });
}
