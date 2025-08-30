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
