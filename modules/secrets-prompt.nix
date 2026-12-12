# Ask for the sops private key on the console at first boot.
#
# Replaces the tty1 login prompt until the key is entered (or 5 minutes pass),
# then `mainframe-secrets` installs it and restarts everything that needs it.
# Opt-in: without this module you run `sudo mainframe-secrets` yourself.
{ config, lib, pkgs, ... }:

{
  systemd.services.sops-key-prompt = {
    description = "Ask for the sops private key (first boot only)";
    wantedBy = [ "multi-user.target" ];
    before = [ "getty@tty1.service" ];
    conflicts = [ "getty@tty1.service" ];
    unitConfig.ConditionPathExists = "!/home/top/.ssh/sops-mainframe";

    serviceConfig = {
      Type = "oneshot";
      TTYPath = "/dev/tty1";
      StandardInput = "tty";
      StandardOutput = "tty";
      StandardError = "tty";
      TimeoutStartSec = "5min";          # then give up and let getty have the tty
      TimeoutStopSec = "5s";
      ExecStart = "/run/current-system/sw/bin/mainframe-secrets";
    };
  };
}
