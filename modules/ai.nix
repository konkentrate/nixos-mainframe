# Inference + search. Both internal-only: no public route.
#
# llama-swap's config is state, not config: the tuning scripts rewrite it, models
# are added and dropped there. It lives at /srv/llm/config.yaml and is created on
# the box, not tracked in git.
{
  config,
  lib,
  pkgs,
  ...
}:

{

  # bind-mount sources must exist before the containers start
  systemd.tmpfiles.rules = [
    "z /var/lib/secrets/llama-swap.env 0640 top users -"
    "d /srv/llm 0755 top root -"
    "d /srv/llm/models 0755 top root -"
    "d /srv/llm/engines 0755 top root -"
    "d /srv/llm/cache 0755 top root -"
    # llama-swap refuses to start without a config; give it a valid empty one.
    # `C` copies only if missing, so a real config is never overwritten.
    "C /srv/llm/config.yaml 0644 top root - ${./llama-swap-default.yaml}"
  ];

  # ------------------------------------------------------------------ SearXNG
  # Stateless (DynamicUser). Used by PiChamber as its web_search backend.
  services.searx = {
    enable = true;
    environmentFile = "/var/lib/secrets/searx.env";

    settings = {
      use_default_settings = true;
      general.instance_name = "Mainframe";

      server = {
        port = 8888;
        bind_address = "127.0.0.1";
        secret_key = "@SEARX_SECRET_KEY@"; # substituted from the env file
        limiter = false;
      };

      search.formats = [
        "html"
        "json"
      ];
    };
  };

  # ------------------------------------------------------------------ llama-swap
  # Owns both 3060s. In config.yaml, split the model list in two:
  #   big/*   → both cards (--split-mode layer), unloaded before a game session
  #   small/* → CUDA_VISIBLE_DEVICES=1, so it stays available while card #0 games
  # Card #1 is also what torsher uses for NVENC (media.nix), by UUID.
  home-manager.users.top.virtualisation.quadlet.containers.llama-swap = {
    autoStart = true;

    # fail loudly if the data disk is not mounted, instead of starting with empty dirs
    quadletConfig.setMountsDependency = "Requires";

    containerConfig = {
      image = "ghcr.io/mostlygeek/llama-swap:unified-cuda";
      publishPorts = [ "127.0.0.1:8080:8080" ];
      devices = [ "nvidia.com/gpu=all" ];
      environmentFiles = [ "/var/lib/secrets/llama-swap.env" ];
      podmanArgs = [ "--ulimit=memlock=-1:-1" ];

      environments = {
        LLAMA_SWAP_CONFIG = "/etc/llama-swap/config.yaml";
        LLAMA_SWAP_LISTEN = "0.0.0.0:8080";
        LLAMA_SWAP_WATCH_CONFIG = "true";
        NVIDIA_VISIBLE_DEVICES = "all";
        NVIDIA_DRIVER_CAPABILITIES = "compute,utility";
        STRATA_ALLOWED_HOSTS = "*";
        STRATA_REQUEST_LINES = "1";
        STRATA_COMPONENTS_DIR = "/opt/engines/strata/data/components";
        STRATA_PROFILE_DIR = "/opt/engines/strata/data/profiles";
        XDG_CONFIG_HOME = "/opt/engines/strata/data/config";
        XDG_STATE_HOME = "/opt/engines/strata/data/state";
        XDG_DATA_HOME = "/opt/engines/strata/data/xdg";
      };

      volumes = [
        "/srv/llm/config.yaml:/etc/llama-swap/config.yaml:ro"
        "/srv/llm/models:/models:ro"
        "/srv/llm/engines:/opt/engines:ro"
        "/srv/llm/cache:/root/.cache:rw"
      ];
    };
  };
}
