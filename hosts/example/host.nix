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
  # users.users.example.hashedPassword = "$6$rounds=4096$YOUR_HASH_HERE";
}
