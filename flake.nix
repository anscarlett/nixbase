{
  description = "Robust NixOS configuration with encryption and desktop";
  
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-24.11";
    home-manager = {
      url = "github:nix-community/home-manager/release-24.11";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    disko = {
      url = "github:nix-community/disko";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    impermanence.url = "github:nix-community/impermanence";
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = { nixpkgs, ... }@inputs:
    let
      lib = import ./lib { inherit (nixpkgs) lib; };
    in {
      nixosConfigurations = lib.mkNixosConfigurations {
        inherit inputs;
        hostsDir = ./hosts;
      };
      
      homeConfigurations = lib.mkHomeConfigurations {
        inherit inputs;
        usersDir = ./users;
      };

      # Development shell with essential tools
      devShells.x86_64-linux.default = nixpkgs.legacyPackages.x86_64-linux.mkShell {
        buildInputs = with nixpkgs.legacyPackages.x86_64-linux; [
          yubikey-manager mkpasswd sops age
        ];
      };
    };
}
