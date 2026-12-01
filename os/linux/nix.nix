{
  # nix-darwin schedules the collection with its own weekly default
  nix.gc = {
    dates = "weekly";
    persistent = true;
  };
}
