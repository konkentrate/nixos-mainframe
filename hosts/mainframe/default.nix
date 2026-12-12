{ config, lib, pkgs, ... }:

let
  # the age/ssh recipient this repo's secrets are encrypted to, read from .sops.yaml
  sopsRecipients =
    lib.concatStringsSep " " (
      map (part: "age1" + lib.head (lib.splitString "\n" part)) (
        lib.tail (lib.splitString "age1" (builtins.readFile ../../.sops.yaml))
      )
    );
in

{
  imports = [
    ./hardware.nix
    ./disko.nix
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

  system.autoUpgrade = {
    enable = true;
    flake = "/home/top/Projects/nixos-mainframe";
    flags = [ "--update-input" "nixpkgs" ];
    dates = "Sun 04:00";
  };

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

  # first boot: create this machine's age key and log its public half
  systemd.services.sops-keygen = {
    description = "Generate this machine's sops age key (first boot only)";
    wantedBy = [ "sysinit.target" ];
    before = [ "sops-install-secrets.service" ];
    unitConfig.ConditionPathExists = "!/var/lib/sops-nix/key.txt";
    unitConfig.DefaultDependencies = "no";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      mkdir -p /var/lib/sops-nix
      ${pkgs.age}/bin/age-keygen -pq=false -o /var/lib/sops-nix/key.txt
      echo "── sops recipient for this machine (add to .sops.yaml) ──"
      ${pkgs.age}/bin/age-keygen -y /var/lib/sops-nix/key.txt
    '';
  };

  # ---------------------------------------------------------------- containers
  virtualisation.podman = {
    enable = true;
    autoPrune.enable = true; # the 115 GB problem, automated away
    dockerCompat = false;
  };

  # ---------------------------------------------------------------- secrets
  sops = {
    # install secrets from a systemd unit instead of an activation script:
    # it can be restarted after the key is dropped in (mainframe-secrets)
    useSystemdActivation = true;
    defaultSopsFile = ../../secrets/secrets.yaml;
    # native age key (classic format) — the path sops looks at by default
    age.keyFile = "/var/lib/sops-nix/key.txt";
  };

  # shown after login, so the key step is impossible to miss even without the prompt
  users.motd = ''

    If services are failing: sudo mainframe-secrets
    (asks for the sops private key, then restarts everything that needs it)

  '';

  # ---------------------------------------------------------------- bootstrap helper
  # `sudo mainframe-secrets` — paste the sops key on first login.
  # Also accepts `mainframe-secrets /path/to/sops-mainframe`.
  environment.systemPackages = [
    (pkgs.writeShellScriptBin "mainframe-secrets" ''
      set -euo pipefail
      key=/var/lib/sops-nix/key.txt
      recipients="${sopsRecipients}"
      keygen="${pkgs.age}/bin/age-keygen"

      if [ "$(id -u)" -ne 0 ]; then echo "run me with sudo" >&2; exit 1; fi

      force=0; src=""
      for a in "$@"; do
        case "$a" in
          --force|-f) force=1 ;;
          --show)     "$keygen" -y "$key" 2>/dev/null || echo "no key yet"; exit 0 ;;
          *) src="$a" ;;
        esac
      done

      mkdir -p /var/lib/sops-nix

      if [ -n "$src" ]; then
        install -m 600 "$src" "$key"
        echo "installed key from $src"
      elif [ ! -s "$key" ] || [ "$force" -eq 1 ]; then
        echo "Paste the age private key (AGE-SECRET-KEY-…), then press Ctrl-D:"
        tmp="$(mktemp)"; trap 'rm -f "$tmp"' EXIT
        cat > "$tmp"
        if ! grep -q "AGE-SECRET-KEY-" "$tmp"; then
          echo "not an age key (expected AGE-SECRET-KEY-…)" >&2
          exit 1
        fi
        install -m 600 "$tmp" "$key"
        echo "key installed"
      fi

      actual="$("$keygen" -y "$key" 2>/dev/null || echo none)"
      case " $recipients " in
        *" $actual "*) ;;
        *)
          echo >&2
          echo "this machine's key is not one of the recipients in .sops.yaml:" >&2
          echo "  this machine: $actual" >&2
          echo "  accepted:" >&2
          for r in $recipients; do echo "    $r" >&2; done
          echo >&2
          echo "either add the first line to .sops.yaml and run" >&2
          echo "  sops updatekeys secrets/secrets.yaml" >&2
          echo "or install the right key: sudo mainframe-secrets /path/to/key" >&2
          exit 2
          ;;
      esac

      if systemctl cat sops-install-secrets.service >/dev/null 2>&1; then
        systemctl restart sops-install-secrets
        sleep 1
        echo "--- /run/secrets ---"
        ls -1 /run/secrets 2>/dev/null || echo "(empty)"
      else
        echo "no sops secrets in this build: enable a module that needs them"
      fi

      for u in searx-init authelia-main; do systemctl restart "$u" 2>/dev/null || true; done
      for u in deadlock pichamber llama-swap torsher; do
        runuser -u top -- env XDG_RUNTIME_DIR=/run/user/1000 systemctl --user restart "$u" 2>/dev/null || true
      done
      echo "done — check: systemctl --failed"
    '')
  ];

  # ---------------------------------------------------------------- locale
  time.timeZone = "Europe/Vienna";
  i18n.defaultLocale = "en_US.UTF-8";
  console.keyMap = "de";
}
