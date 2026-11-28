{ pkgs, ... }:

{
  programs.bash = {
    enable = true;
    shellAliases = {
      ssk = "kitty +kitten ssh";
      nrs = "sudo nixos-rebuild switch --flake 'path:/srv/nix-conf?dir=flakes/desktop#nixos'";
      nfu = "nix flake update --flake 'path:/srv/nix-conf?dir=flakes/desktop'";
    };
  };
}
