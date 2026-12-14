# Media: torsher only. It does its own torrenting, and the two trackers are
# configured as manual Torznab sources inside torsher — no Jackett.
{ config, ... }:

{
  systemd.tmpfiles.rules = [
    "d /home/top/.local/state/torsher 0755 top users -"
    "d /srv/media 0755 top users -"
    "d /srv/media/library 0755 top users -"
    "d /srv/media/downloads/torsher 0755 top users -"
  ];

  home-manager.users.top.virtualisation.quadlet.containers.torsher = {
    autoStart = true;

    # fail loudly if the data disk is not mounted, instead of starting with empty dirs
    quadletConfig.setMountsDependency = "Requires";

    containerConfig = {
      # pinned by digest once you settle on a version; :beta floats for now
      image = "ghcr.io/konkentrate/torsher:beta";
      publishPorts = [ "127.0.0.1:8081:8080" ];
      userns = "keep-id";
      # Transcoding: torsher probes encoders itself (services/media/accel.ts) and
      # prefers a GPU one. Three devices are exposed:
      #   /dev/dri                     iGPU (VAAPI) — 1080p
      #   GPU-e93cf1dd-…               card #2 (NVENC) — 4K, and it stays free while gaming
      # Address it by UUID, not index: PCIe enumeration reorders, UUIDs do not.
      devices = [
        "/dev/dri"
        "nvidia.com/gpu=GPU-e93cf1dd-83ff-d881-8e3b-17a420265615"
      ];

      environments = {
        PUID = "1000";
        PGID = "1000";
        TZ = "Europe/Vienna";
        TRUST_PROXY = "127.0.0.1";
        LIBRARY_PATH = "/media/library";
        DOWNLOADS_PATH = "/media/downloads/torsher";
        TORSHER_SOURCE_URL = "https://github.com/konkentrate/torsher";
      };

      volumes = [
        "/home/top/.local/state/torsher:/data:Z" # its own state (99 MB)
        "/srv/media:/media:Z" # shared bulk data
      ];
    };
  };

  services.caddy.virtualHosts."tor.top-industries.org" = {
    useACMEHost = "top-industries.org";
    extraConfig = ''
      import authelia
      reverse_proxy 127.0.0.1:8081
    '';
  };
}
