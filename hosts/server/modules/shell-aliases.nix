{
  programs.bash.shellAliases = {
    # Replace /path/to/nix-config with the server's checkout path.
    nrs = "sudo nixos-rebuild switch --flake 'path:/home/hbarn/hbarn-nixos-conf?dir=flakes/server#server'";
    nfu = "nix flake update --flake 'path:/home/hbarn/hbarn-nixos-conf?dir=flakes/server'";
  };
}
