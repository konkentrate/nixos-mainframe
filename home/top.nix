{ config, pkgs, ... }:

{
  home.username = "top";
  home.homeDirectory = "/home/top";
  home.stateVersion = "25.11";

  programs.fish = {
    enable = true;
    shellAbbrs = {
      # only if you clone the repo onto the server
      rebuild = "sudo nixos-rebuild switch --flake ~/nixos-mainframe#mainframe";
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

  home.packages = with pkgs; [
    curl
    jq
    ripgrep
    htop
    btop
    dig
    podman
    nano
    vim
  ];
}
