{ config, pkgs, ... }:

{
  home.username = "top";
  home.homeDirectory = "/home/top";
  home.stateVersion = "25.11";

  programs.fish = {
    enable = true;
    shellAbbrs = {
      rebuild = "sudo nixos-rebuild switch --flake ~/Projects/nixos-mainframe#mainframe";
      gaming = "sudo systemctl start greetd";
      server = "sudo systemctl stop greetd";
      q = "systemctl --user status 'container-*' --no-pager";
    };
  };

  programs.bash.enable = true;

  programs.git = {
    enable = true;
    settings = {
      user = {
        name = "konkentrate";
        email = "top.adrian@outlook.com";
      };
      init.defaultBranch = "main";
      pull.rebase = true;
    };
  };

  # so `sops secrets/secrets.yaml` works without extra flags
  home.sessionVariables.SOPS_AGE_SSH_PRIVATE_KEY_FILE = "/home/top/.ssh/sops-mainframe";

  home.packages = with pkgs; [
    curl
    jq
    ripgrep
    htop
    btop
    dig
    podman
    sops
    age
    nano
    vim
  ];
}
