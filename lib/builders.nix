# Configuration builders with validation
{ lib }:
let
  utils = import ./utils.nix { inherit lib; };
in {
  mkNixosConfigurations = { inputs, hostsDir }:
    let
      hostDirs = utils.discoverDirs hostsDir;
      
      mkHost = hostname: _:
        let
          hostPath = utils.validateHostConfig (hostsDir + "/${hostname}");
          hostConfig = hostPath + "/host.nix";
          system = utils.getSystemArch hostname;
        in lib.nameValuePair hostname {
          inherit system;
          modules = [ 
            (import hostConfig inputs)
            inputs.home-manager.nixosModules.home-manager
            inputs.disko.nixosModules.disko
            inputs.impermanence.nixosModules.impermanence
            inputs.sops-nix.nixosModules.sops
            { networking.hostName = hostname; }
          ];
        };

      hosts = builtins.listToAttrs (lib.mapAttrsToList mkHost hostDirs);
    in
      if hosts == {}
      then throw "No valid host configurations found in ${toString hostsDir}. Create one with: mkdir -p hosts/myhost && cp hosts/example/host.nix hosts/myhost/"
      else builtins.mapAttrs (name: hostConfig:
        inputs.nixpkgs.lib.nixosSystem {
          inherit (hostConfig) system;
          specialArgs = { inherit inputs; };
          modules = hostConfig.modules ++ [
            {
              home-manager.useGlobalPkgs = true;
              home-manager.useUserPackages = true;
              home-manager.extraSpecialArgs = { inherit inputs; };
            }
          ];
        }
      ) hosts;

  mkHomeConfigurations = { inputs, usersDir }:
    let
      userDirs = utils.discoverDirs usersDir;
      
      mkUser = username: _:
        let
          userPath = usersDir + "/${username}";
          userConfig = userPath + "/user.nix";
        in lib.nameValuePair username 
          (if builtins.pathExists userConfig 
           then import userConfig inputs
           else {});

      users = builtins.listToAttrs (lib.mapAttrsToList mkUser userDirs);
    in
      builtins.mapAttrs (name: userConfig:
        inputs.home-manager.lib.homeManagerConfiguration {
          pkgs = inputs.nixpkgs.legacyPackages.x86_64-linux;
          modules = [ userConfig ];
        }
      ) users;
}
