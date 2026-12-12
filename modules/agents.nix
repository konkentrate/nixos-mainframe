# Agent workspace. Stock upstream image, auto-updating, no custom build.
#
# What used to require a custom image, and what replaces it:
#   UI root patch  → HOME=/home/top; Node's os.homedir() follows $HOME, so the
#                    folder picker starts at the mounted tree by itself
#   chromium       → mounted from nixpkgs at /opt/extras (the app looks it up on PATH)
#   bzip2 (STT)    → same mount, statically linked, so it runs on the Debian base
#   nono sandbox   → off by default upstream; add it to `extras` if you enable it
#
# Result: `podman auto-update` keeps PiChamber current like every other service.
{ config, pkgs, ... }:

let
  # Binaries injected into the upstream image at runtime.
  extras = pkgs.symlinkJoin {
    name = "pichamber-extras";
    paths = [
      pkgs.chromium # in-app server browser
      pkgs.pkgsStatic.bzip2 # STT model extraction
    ];
  };
in

{
  systemd.tmpfiles.rules = [
    "z /var/lib/secrets/pichamber.env 0640 top users -"
    "d /home/top/.local/state/pichamber 0755 top users -"
    "d /home/top/.local/state/pichamber/config 0755 top users -"
    "d /home/top/Projects 0755 top users -"
    "d /home/top/.pi 0755 top users -"
    "d /home/top/.pi/agent 0755 top users -"
    # Pi's web search talks to the host-side SearXNG now; `C` = create if missing
    "C /home/top/.pi/agent/web-search.json 0644 top users - ${./pi-web-search.json}"
  ];

  home-manager.users.top.virtualisation.quadlet.containers.pichamber = {
    autoStart = true;

    containerConfig = {
      image = "ghcr.io/ryderasking/pichamber:1.1.3";
      autoUpdate = "registry"; # ← the point: no manual rebuilds
      publishPorts = [ "127.0.0.1:32145:3000" ];
      userns = "keep-id:uid=1000,gid=1000";
      environmentFiles = [ "/var/lib/secrets/pichamber.env" ];

      environments = {
        # os.homedir() = the UI root and the browse root, without patching the app
        HOME = "/home/top";
        # injected binaries first, then the image's own PATH
        PATH = "/opt/extras/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin";
      };

      volumes = [
        "${extras}:/opt/extras:ro" # chromium, bzip2
        "/nix/store:/nix/store:ro" # their closures
        "/home/top/.local/state/pichamber/config:/home/top/.config/pichamber"
        "/home/top/.pi/agent:/home/top/.pi/agent"
        "/home/top/Projects:/home/top/Projects"
      ];
    };
  };

  services.caddy.virtualHosts."pi.top-industries.org" = {
    useACMEHost = "top-industries.org";
    extraConfig = ''
      import authelia
      reverse_proxy 127.0.0.1:32145
    '';
  };
}
