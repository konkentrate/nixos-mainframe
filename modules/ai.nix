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
  sops.secrets."searx/env" = { };
  # rootless podman reads this as `top`, so it cannot be root-only
  sops.secrets."llama-swap/env" = {
    owner = "top";
    mode = "0400";
  };

  # bind-mount sources must exist before the containers start
  systemd.tmpfiles.rules = [
    "d /srv/llm 0755 top root -"
    "d /srv/llm/models 0755 top root -"
    "d /srv/llm/engines 0755 top root -"
    "d /srv/llm/cache 0755 top root -"
  ];

  # ------------------------------------------------------------------ SearXNG
  # Stateless (DynamicUser). Used by PiChamber as its web_search backend.
  services.searx = {
    enable = true;
    environmentFile = config.sops.secrets."searx/env".path;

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
  # Owns both 3060s. Groups:
  #   big/*   → both cards (--split-mode layer). Unloaded before a game session.
  #   small/* → CUDA_VISIBLE_DEVICES=1, stays available while gaming.
  home-manager.users.top.virtualisation.quadlet.containers.llama-swap = {
    autoStart = true;

    # fail loudly if the data disk is not mounted, instead of starting with empty dirs
    quadletConfig.setMountsDependency = "Requires";

    containerConfig = {
      image = "ghcr.io/mostlygeek/llama-swap:unified-cuda";
      publishPorts = [ "127.0.0.1:8080:8080" ];
      devices = [ "nvidia.com/gpu=all" ];
      environmentFiles = [ config.sops.secrets."llama-swap/env".path ];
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
