# Ops: admin UI, test deploy, and the Strata metrics collector.
{ config, lib, pkgs, ... }:

{
  sops.secrets."deadlook/env" = {
    owner = "top"; # rootless podman reads it as top
    mode = "0400";
  };

  systemd.tmpfiles.rules = [ "d /home/top/.local/state/deadlook 0755 top users -" ];

  # ------------------------------------------------------------------ cockpit
  # The control plane. Every service on this box is a systemd unit — host
  # services AND quadlets (container-torsher.service, container-llama-swap.service),
  # so Cockpit's Services page is the one place to check / stop / restart / read logs.
  services.cockpit = {
    enable = true;
    port = 9090;
    openFirewall = false; # Caddy is the only listener
    plugins = [ pkgs.cockpit-podman pkgs.cockpit-files ];

    settings.WebService = {
      AllowUnencrypted = true; # Caddy terminates TLS
      # cockpit rejects websockets whose Origin it does not know
      Origins = lib.mkForce "https://cockpit.top-industries.org";
    };
  };

  services.caddy.virtualHosts."cockpit.top-industries.org" = {
    useACMEHost = "top-industries.org";
    extraConfig = ''
      import authelia
      reverse_proxy 127.0.0.1:9090
    '';
  };

  # ------------------------------------------------------------------ deadlook
  home-manager.users.top.virtualisation.quadlet.containers.deadlook = {
    autoStart = true;

    containerConfig = {
      image = "ghcr.io/konkentrate/deadlook:main"; # floating: it is a test deploy
      publishPorts = [ "127.0.0.1:3000:3000" ];
      environmentFiles = [ config.sops.secrets."deadlook/env".path ];
      volumes = [ "/home/top/.local/state/deadlook:/app/data:Z" ];
    };
  };

  services.caddy.virtualHosts."strata.top-industries.org" = {
    useACMEHost = "top-industries.org";
    extraConfig = ''
      import authelia
      reverse_proxy 127.0.0.1:3000
    '';
  };

  # ------------------------------------------------------------------ metrics
  # Script lives with the llama-swap tooling on the data disk.
  systemd.user.services.strata-metrics-collector = {
    description = "Capture Strata request and cache metrics";
    wantedBy = [ "default.target" ];
    after = [ "container-llama-swap.service" ];
    serviceConfig = {
      Type = "simple";
      WorkingDirectory = "/srv/llm";
      UMask = "0077";
      ExecStart = "${pkgs.python3}/bin/python3 /srv/llm/scripts/strata_metrics_collector.py";
      Restart = "always";
      RestartSec = 5;
    };
  };
}
