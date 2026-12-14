{ config, lib, pkgs, ... }:


{
  imports = [
    ./hardware.nix
    ./disko.nix
    ../../modules/secrets.nix
  ];

  # Set once at install time, never change it.
  system.stateVersion = "25.11";

  # ---------------------------------------------------------------- nix
  nix.settings = {
    experimental-features = [ "nix-command" "flakes" ];
    auto-optimise-store = true;
    trusted-users = [ "root" "top" ];
  };

  nix.gc = {
    automatic = true;
    dates = "weekly";
    options = "--delete-older-than 14d";
  };

  # No autoUpgrade: the repo is private and does not live on the server.
  # Deploy from your laptop instead:
  #   nixos-rebuild switch --flake .#mainframe \
  #     --target-host top@mainframe --use-remote-sudo --build-host localhost
  # Enable again once you clone the repo onto the box (needs a deploy key).
  system.autoUpgrade.enable = false;

  # nvidia driver and steam are unfree
  nixpkgs.config.allowUnfree = true;

  # ---------------------------------------------------------------- boot
  boot.loader.systemd-boot.enable = true;
  boot.loader.efi.canTouchEfiVariables = true;
  boot.loader.systemd-boot.configurationLimit = 10; # generations kept for rollback
  boot.kernelPackages = pkgs.linuxPackages_latest;

  # zram only, no disk swap (unchanged from today)
  zramSwap.enable = true;

  # ---------------------------------------------------------------- network
  networking = {
    hostName = "Mainframe";
    networkmanager.enable = true;

    # Caddy is the only listener; everything else binds 127.0.0.1
    firewall = {
      enable = true;
      allowedTCPPorts = [ 22 80 443 ];
      # UDP 443 only if you enable Caddy's HTTP/3
    };
  };

  services.openssh = {
    enable = true;
    settings = {
      # password login for LAN devices. If you ever expose 22 to the internet,
      # turn this back off — it is the one credential-guessing surface here.
      PasswordAuthentication = true;
      KbdInteractiveAuthentication = true;
      PermitRootLogin = "no";
    };
  };

  # ---------------------------------------------------------------- users
  users.users.top = {
    isNormalUser = true;
    uid = 1000; # must stay 1000: rootless podman keep-id + bind mounts
    extraGroups = [ "wheel" "podman" ];
    subUidRanges = [ { startUid = 100000; count = 65536; } ];
    subGidRanges = [ { startGid = 100000; count = 65536; } ];
    # first-login password, change it with `passwd` — it is visible in the store
    initialPassword = "changeme";

    # run the systemd *user* manager without an interactive login:
    # home-manager activation and every rootless quadlet are user units
    linger = true;

    openssh.authorizedKeys.keys = [
      # carried over from the current install so existing access keeps working —
      # replace/add your laptop and phone keys here
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDXhzg3cTxACIag9fyfyT7mxBpNkN/9+APS2QbudysWl pi-web-to-mainframe"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOw2+emfedy9gBevePTimC/f1oOepnN5YCTcZhCV05Jb pichamber"
    ];
  };

  security.sudo.wheelNeedsPassword = true;

  # home-manager's activation refuses to run without a profile directory
  # (activation-init.sh: "Could not find suitable profile directory")
  # tmpfiles' `d` does not create parents, so each level is declared
  systemd.tmpfiles.rules = [
    "d /home/top/.local 0755 top users -"
    "d /home/top/.local/state 0755 top users -"
    "d /home/top/.local/state/nix 0755 top users -"
    "d /home/top/.local/state/nix/profiles 0755 top users -"
    "d /home/top/.local/state/home-manager 0755 top users -"
  ];

  # user-level activation can be slow on first boot (many files, cold cache);
  # the default timeout aborts it halfway and leaves the quadlets ungenerated
  systemd.services.home-manager-top.serviceConfig.TimeoutStartSec = lib.mkForce "15min";

  # ---------------------------------------------------------------- containers
  virtualisation.podman = {
    enable = true;
    autoPrune.enable = true; # the 115 GB problem, automated away
    dockerCompat = false;
  };

  # shown after login, so the key step is impossible to miss even without the prompt
  users.motd = ''

    First boot credentials: /root/mainframe-credentials.txt

  '';

  # ---------------------------------------------------------------- secrets
  # generated on first boot by modules/secrets.nix
  # ---------------------------------------------------------------- locale
  time.timeZone = "Europe/Vienna";
  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "de";
}
