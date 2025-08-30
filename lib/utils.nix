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
