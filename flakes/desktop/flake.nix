{
  description = "Desktop NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    nixpkgs-stable.url = "github:NixOS/nixpkgs?ref=release-26.05";

    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };

    plasma-manager = {
      url = "github:nix-community/plasma-manager";
      inputs.nixpkgs.follows = "nixpkgs";
      inputs.home-manager.follows = "home-manager";
    };
  };

  outputs = { nixpkgs, nixpkgs-stable, home-manager, plasma-manager, ... }:
    let
      overlays = [
        (import ../../overlays/ps4-pkg-tools.nix)
        (import ../../overlays/pcpanel.nix)
        (import ../../overlays/rpcs3.nix)
      ];
    in
    {
      nixosConfigurations.nixos = nixpkgs.lib.nixosSystem {
        system = "x86_64-linux";

        modules = [
          ../../hosts/desktop/configuration.nix
          home-manager.nixosModules.home-manager
          {
            nixpkgs.overlays = overlays;
          }
          {
            home-manager.useGlobalPkgs = true;
            home-manager.useUserPackages = true;

            home-manager.extraSpecialArgs.stable = import nixpkgs-stable {
              system = "x86_64-linux";
              inherit overlays;
              config.allowUnfree = true;
            };

            home-manager.users.hbarn.imports = [
              ../../home/hbarn/home.nix
            ];

            home-manager.users.hhinoki.imports = [
              plasma-manager.homeModules.plasma-manager
              ../../home/hhinoki/home.nix
            ];
          }
        ];
      };
    };
}
