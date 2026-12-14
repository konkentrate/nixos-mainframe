# Search block: SearXNG, stateless, internal only. Backs Pi's web_search.
{ config, pkgs, ... }:

{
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
}
