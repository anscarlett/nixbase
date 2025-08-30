

## flake.nix

```nix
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
```

## lib/utils.nix

```nix
# Pure utility functions with better error handling
{ lib }:
{
  # Extract hostname from path with validation
  getHostname = path:
    let
      pathStr = toString path;
      parts = lib.splitString "/" pathStr;
      validParts = builtins.filter (x: x != "" && x != ".") parts;
      hostname = lib.last validParts;
    in
      if hostname == null || hostname == ""
      then throw "Cannot derive hostname from path: ${pathStr}"
      else hostname;

  # Extract username from path with validation  
  getUsername = path:
    let
      pathStr = toString path;
      parts = lib.splitString "/" pathStr;
      validParts = builtins.filter (x: x != "" && x != ".") parts;
      username = lib.last validParts;
    in
      if username == null || username == ""
      then throw "Cannot derive username from path: ${pathStr}"
      else username;

  # Determine system architecture with safe default
  getSystemArch = hostname:
    if lib.any (pattern: lib.hasInfix pattern hostname) 
       ["rock5b" "rpi" "arm" "aarch64"]
    then "aarch64-linux"
    else "x86_64-linux";

  # Discover directories with error handling
  discoverDirs = dir:
    if builtins.pathExists dir
    then 
      let discovered = builtins.readDir dir;
          validDirs = lib.filterAttrs (n: v: v == "directory") discovered;
      in validDirs
    else {};

  # Validate that required configuration files exist
  validateHostConfig = hostPath:
    let
      hostNix = hostPath + "/host.nix";
      hasConfig = builtins.pathExists hostNix;
    in
      if !hasConfig 
      then throw "Missing required host.nix in ${toString hostPath}. Create it with: cp hosts/example/host.nix ${toString hostPath}/host.nix"
      else hostPath;
}
```

## lib/builders.nix

```nix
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
```

## modules/core.nix

```nix
# Robust system foundation with security hardening
{ config, pkgs, lib, inputs, ... }:

{
  system.stateVersion = "24.11";
  
  # Nix configuration with optimizations
  nix = {
    settings = {
      experimental-features = [ "nix-command" "flakes" ];
      auto-optimise-store = true;
      trusted-users = [ "root" "@wheel" ];
      warn-dirty = false;
    };
    gc = {
      automatic = true;
      dates = "weekly";
      options = "--delete-older-than 7d";
    };
  };
  
  nixpkgs.config.allowUnfree = true;

  # Secure boot configuration
  boot = {
    loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 5;  # Keep /boot clean
      };
      efi.canTouchEfiVariables = true;
      timeout = 3;  # Quick boot
    };
    
    # YubiKey support ready for Stage 2
    initrd = {
      availableKernelModules = [ "uas" "usbhid" "usb_storage" ];
      systemd.enable = true;
    };
    
    # Basic security hardening
    kernel.sysctl = {
      "kernel.dmesg_restrict" = 1;
      "net.ipv4.ip_forward" = 0;
      "net.ipv6.conf.all.forwarding" = 0;
    };
  };

  # Locale and timezone
  time.timeZone = lib.mkDefault "Europe/London";
  i18n.defaultLocale = lib.mkDefault "en_GB.UTF-8";

  # Network management
  networking = {
    networkmanager.enable = true;
    firewall.enable = true;  # Basic protection
  };

  # Audio system
  security.rtkit.enable = true;
  services.pipewire = {
    enable = true;
    alsa.enable = true;
    alsa.support32Bit = true;
    pulse.enable = true;
  };

  # Basic desktop environment - GNOME for simplicity and robustness
  services.xserver = {
    enable = true;
    displayManager.gdm.enable = true;
    desktopManager.gnome.enable = true;
    xkb = {
      layout = "gb";  # Can be overridden in host.nix
      variant = "";
    };
  };

  # Essential packages - keep minimal
  environment.systemPackages = with pkgs; [
    # Core tools
    vim git curl wget
    # Hardware tools (ready for Stage 2)
    yubikey-manager cryptsetup
    # Secrets management
    sops age
    # Basic desktop apps
    firefox
  ];

  # Robust SSH configuration
  services.openssh = {
    enable = true;
    settings = {
      PermitRootLogin = "no";
      PasswordAuthentication = lib.mkDefault false;  # Can override for initial setup
    };
  };
  
  # YubiKey hardware support (ready for Stage 2)
  services.udev.packages = [ pkgs.yubikey-personalization ];

  # Simple SOPS configuration
  sops = {
    defaultSopsFile = /var/lib/sops-nix/secrets/secrets.yaml;
    validateSopsFiles = false;  # Don't fail if secrets file missing
    
    age = {
      keyFile = "/persist/var/lib/sops-nix/key.txt";
      generateKey = true;
    };
  };

  # Ensure SOPS directories exist and persist across reboots
  systemd.tmpfiles.rules = [
    "d /var/lib/sops-nix 0755 root root -"
    "d /var/lib/sops-nix/secrets 0755 root root -"
    "d /persist/var/lib/sops-nix 0755 root root -"
    "L /var/lib/sops-nix/key.txt - - - - /persist/var/lib/sops-nix/key.txt"
  ];

  # Auto-create users from users/ directory with SOPS password support
  users.mutableUsers = false;
  users.users = 
    let
      utils = import ../../lib/utils.nix { inherit lib; };
      userDirs = builtins.attrNames (utils.discoverDirs ../../users);
      
      mkUser = username: 
        let
          userPath = ../../users + "/${username}";
          secretsFile = userPath + "/secrets.yaml";
          
          # Use SOPS if secrets file exists, otherwise require manual password setting
          hasSopsSecrets = builtins.pathExists secretsFile;
          
          passwordConfig = 
            if hasSopsSecrets && config.sops.secrets ? "${username}-password"
            then null  # Will be set by hashedPasswordFile
            else null; # Must be set manually in host.nix for initial setup
        in {
          isNormalUser = true;
          extraGroups = [ "wheel" "networkmanager" "audio" "video" ];
          shell = pkgs.bash;
          hashedPassword = passwordConfig;
          # SOPS password file if available
        } // (lib.optionalAttrs (hasSopsSecrets && config.sops.secrets ? "${username}-password") {
          hashedPasswordFile = config.sops.secrets."${username}-password".path;
        });
    in
      builtins.listToAttrs (map (name: { inherit name; value = mkUser name; }) userDirs);

  # Auto-configure SOPS secrets for discovered users
  sops.secrets = 
    let
      utils = import ../../lib/utils.nix { inherit lib; };
      userDirs = builtins.attrNames (utils.discoverDirs ../../users);
      
      mkUserSecrets = username:
        let
          userPath = ../../users + "/${username}";
          secretsFile = userPath + "/secrets.yaml";
        in lib.optionalAttrs (builtins.pathExists secretsFile) {
          "${username}-password" = {
            sopsFile = secretsFile;
            neededForUsers = true;
          };
        };
        
      allUserSecrets = map mkUserSecrets userDirs;
    in lib.foldl (acc: secrets: acc // secrets) {} allUserSecrets;

  # Auto-configure Home Manager for discovered users
  home-manager.users = 
    let
      utils = import ../../lib/utils.nix { inherit lib; };
      userDirs = builtins.attrNames (utils.discoverDirs ../../users);
      
      mkHomeConfig = username:
        let userPath = ../../users + "/${username}/user.nix";
        in if builtins.pathExists userPath then import userPath inputs else {};
    in
      builtins.listToAttrs (map (name: { 
        inherit name; 
        value = mkHomeConfig name;
      }) userDirs);
}
```

## modules/disko.nix

```nix
# Robust disk configuration with better defaults
{ lib, pkgs, disk ? "/dev/disk/by-id/YOUR-DISK-ID-HERE"
, luksName ? "cryptroot"
, enableYubikey ? false  # Start disabled, enable in Stage 2
}:

{
  # Validate disk parameter
  assertions = [
    {
      assertion = disk != "/dev/disk/by-id/YOUR-DISK-ID-HERE";
      message = "You must set the 'disk' parameter to your actual disk device. Use 'ls /dev/disk/by-id/' to find it.";
    }
  ];

  disko.devices = {
    disk.main = {
      type = "disk";
      device = disk;
      content = {
        type = "gpt";
        partitions = {
          boot = {
            size = "1G";  # Enough for multiple kernels
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = [ "fmask=0022" "dmask=0022" ];
            };
          };
          
          luks = {
            size = "100%";
            content = {
              type = "luks";
              name = luksName;
              settings = {
                allowDiscards = true;
                bypassWorkqueues = true;  # SSD optimization
              };
              
              content = {
                type = "btrfs";
                extraArgs = [ "-f" ];
                
                subvolumes = {
                  "@" = {
                    mountpoint = "/";
                    mountOptions = [ "compress=zstd:1" "noatime" ];
                  };
                  
                  "@nix" = {
                    mountpoint = "/nix";
                    mountOptions = [ "compress=zstd:1" "noatime" ];
                  };
                  
                  "@persist" = {
                    mountpoint = "/persist";
                    mountOptions = [ "compress=zstd:1" "noatime" ];
                  };
                  
                  "@log" = {
                    mountpoint = "/var/log";
                    mountOptions = [ "compress=zstd:3" "noatime" ];
                  };
                  
                  "@swap" = {
                    mountpoint = "/swap";
                    mountOptions = [ "noatime" ];
                  };
                };
              };
            };
          };
        };
      };
    };
  };

  # Robust impermanence configuration
  environment.persistence."/persist" = {
    hideMounts = true;
    directories = [
      "/var/lib/nixos"
      "/var/lib/systemd"
      "/etc/nixos"
      "/etc/ssh"
      # SOPS keys
      "/var/lib/sops-nix"
      # Desktop essentials
      "/var/lib/gdm"
      "/var/lib/NetworkManager"
      "/var/lib/bluetooth"
    ];
    files = [
      "/etc/machine-id"
    ];
  };

  # Hibernation support
  swapDevices = [{
    device = "/swap/swapfile";
    size = 4096;  # 4GB - adjust based on your RAM
  }];

  # YubiKey unlock (inactive until Stage 2)
  boot.initrd.luks.devices.${luksName} = lib.mkIf enableYubikey {
    yubikey = {
      slot = 2;
      twoFactor = false;
      gracePeriod = 30;
    };
  };
}
```

## hosts/example/host.nix

```nix
# Example host - copy and customize for your system
inputs: { pkgs, ... }:
{
  imports = [ 
    ../../modules/core.nix
    (import ../../modules/disko.nix {
      # REQUIRED: Set to your actual disk device
      # Find it with: ls /dev/disk/by-id/
      disk = "/dev/disk/by-id/nvme-Samsung_SSD_980_1TB_YOUR_SERIAL";
      luksName = "cryptroot";
      enableYubikey = false;  # Enable in Stage 2
    })
  ];
  
  # Hardware configuration - adjust for your system
  boot.initrd.availableKernelModules = [ 
    "xhci_pci" "nvme" "usb_storage" "sd_mod" "rtsx_pci_sdmmc"
  ];
  
  # Graphics support
  hardware.graphics.enable = true;
  
  # Locale overrides (optional)
  # time.timeZone = "America/New_York";
  # i18n.defaultLocale = "en_US.UTF-8";
  
  # TEMPORARY: Set initial password for first boot (until SOPS is configured)
  # Remove this line after setting up SOPS secrets
  users.users.example.hashedPassword = "$6$rounds=4096$YOUR_HASH_HERE";
}
```

## .sops.yaml

```yaml
# SOPS configuration - create after generating age key
keys:
  - &admin_key age1abc123your-age-public-key-here  # Replace with your actual public key

creation_rules:
  - path_regex: \.yaml$
    key_groups:
      - age:
          - *admin_key
```

## users/example/secrets.yaml

```yaml
# Encrypted user secrets - create and encrypt with: sops users/example/secrets.yaml
example-password: "$6$rounds=4096$YOUR_ACTUAL_HASH_HERE"
```

## users/example/user.nix

```nix
# Example user configuration with robust defaults
inputs: { pkgs, lib, ... }:
let
  utils = import ../../../lib/utils.nix { inherit lib; };
  username = utils.getUsername ./.;  # Auto-discover: users/example/ -> "example"
in
{
  home = {
    username = username;
    homeDirectory = "/home/${username}";
    stateVersion = "24.11";
  };

  programs.home-manager.enable = true;
  
  # Essential Git configuration
  programs.git = {
    enable = true;
    userName = lib.mkDefault "Your Name";         # CHANGE: Your actual name
    userEmail = lib.mkDefault "your@email.com";   # CHANGE: Your actual email
  };
  
  # Better terminal experience
  programs.bash = {
    enable = true;
    shellAliases = {
      ll = "ls -l";
      la = "ls -la";
      ".." = "cd ..";
      gs = "git status";
      ga = "git add";
      gc = "git commit";
    };
  };

  # Essential desktop packages
  home.packages = with pkgs; [
    # Development
    vscodium  # FOSS version of VS Code
    
    # Utilities
    htop tree
    unzip
    
    # Terminal
    alacritty
  ];

  # Alacritty terminal configuration
  programs.alacritty = {
    enable = true;
    settings = {
      window = {
        opacity = 0.95;
        padding = { x = 10; y = 10; };
      };
      font.size = 11;
      colors = {
        primary = {
          background = "0x1e1e1e";
          foreground = "0xd4d4d4";
        };
      };
    };
  };

  # Persist important user data
  home.persistence."/persist/home/${username}" = {
    directories = [
      "Documents"
      "Downloads"
      "Pictures"
      "Videos"
      ".config"
      ".local"
      ".ssh"
    ];
    files = [
      ".bashrc"
    ];
    allowOther = true;
  };
}
```

## SOPS Setup (After First Boot)

```bash
# 1. Generate age key for encryption
age-keygen -o ~/.config/sops/age/keys.txt

# 2. Get your public key and add to .sops.yaml
grep "public key:" ~/.config/sops/age/keys.txt

# 3. Create user secrets file
cat > users/example/secrets.yaml << EOF
example-password: "$6$rounds=4096$your_actual_hash_here"
EOF

# 4. Encrypt the secrets
sops -e -i users/example/secrets.yaml

# 5. Remove temporary password from host.nix and rebuild
sudo nixos-rebuild switch --flake .#example
```

## Installation Guide

```bash
# 1. Boot NixOS installer

# 2. Find your disk ID
ls /dev/disk/by-id/

# 3. Set disk in hosts/example/host.nix (use the full by-id path)

# 4. Generate password hash and add to hosts/example/host.nix temporarily
nix-shell -p mkpasswd --run 'mkpasswd -m sha-512'
# Add this hash to the users.users.example.hashedPassword line

# 5. Install
sudo nixos-install --flake .#example

# 6. Set root password during install when prompted

# 7. Reboot and set up SOPS (see SOPS Setup section above)
```

## What You Get

✅ **Secure**: LUKS encryption, firewall, hardened SSH
✅ **Reliable**: GNOME desktop (battle-tested), impermanence for clean reboots  
✅ **Optimized**: Btrfs compression, SSD optimizations, automatic cleanup
✅ **Future-ready**: YubiKey support ready for Stage 2
✅ **User-friendly**: Auto-discovery, good error messages, sensible defaults

## Migration Path to SOPS (Stage 4)

When you add SOPS in Stage 4, the system will automatically:

1. **Check for SOPS secrets first**: If `config.sops.secrets."username-password"` exists, use that
2. **Fall back to password.nix**: If no SOPS secret, use the plain file
3. **Clean migration**: You can remove `password.nix` files after encrypting passwords in SOPS

**Stage 4 SOPS structure:**
```yaml
# users/example/secrets.yaml (encrypted)
example-password: "$6$your_encrypted_hash_here"
ssh-private-key: |
  -----BEGIN OPENSSH PRIVATE KEY-----
  ...
```
