# Gaming mode: nothing at boot, Steam Game Mode on demand.
#
#   systemctl start greetd   → unload models, start gamescope + Steam
#   systemctl stop greetd    → end session, models load again on demand
#
{ config, lib, pkgs, ... }:

{
  # everything Steam needs, only installed when this module is enabled
  hardware.graphics = {
    enable = true;
    enable32Bit = true; # proton
  };
  hardware.bluetooth.enable = true; # 8BitDo over BT
  hardware.steam-hardware.enable = true; # udev + uinput for Steam Input
  hardware.xpadneo.enable = true;

  services.pipewire = {
    enable = true;
    alsa.enable = true;
    pulse.enable = true;
  };

  programs.steam.enable = true;
  programs.gamescope.enable = true;
  environment.systemPackages = [ pkgs.lutris ];

  # Boot stays headless: greetd is wanted by graphical.target only.
  systemd.defaultUnit = lib.mkForce "multi-user.target";

  services.greetd = {
    enable = true;

    # autologin + no restart loop: when the session ends, greetd exits.
    # (services.greetd.restart defaults to false when initial_session is set)
    settings.initial_session = {
      user = "top";
      command = "${config.programs.gamescope.package}/bin/gamescope --steam -- steam -gamepadui";
    };
  };

  # Free card #1 (and any model spanning both cards) before the session starts.
  # llama-swap keeps running: models pinned to card #2 stay available.
  systemd.services.greetd.preStart = ''
    ${pkgs.curl}/bin/curl -fsS -X POST http://127.0.0.1:8080/unload || true
  '';

  # With two 3060s + the iGPU, gamescope picks the first DRM card it finds.
  # Pin the card that drives the TV; check which is which with
  #   ls -l /dev/dri/by-path/
  # environment.sessionVariables.WLR_DRM_DEVICES = "/dev/dri/card0";
  #
  # Inference keeps working on the other card: see modules/ai.nix (small/*).

  # Steam must exist for the session's user; programs.steam.enable adds it.
  # Non-Steam/torrented games: install via lutris or protontricks, then add
  # the resulting executable as a Steam shortcut so Game Mode can launch it.
}
