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
