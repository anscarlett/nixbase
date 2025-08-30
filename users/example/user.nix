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
    stateVersion = "25.05";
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
