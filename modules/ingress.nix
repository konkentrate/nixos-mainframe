# Edge: TLS, routing, auth. The only public listener on the box.
{ config, lib, pkgs, ... }:

{
  # ------------------------------------------------------------------ secrets
  sops.secrets = {
    "authelia/jwt" = { };
    "authelia/storage" = { };
    "authelia/session" = { };
    "authelia/users" = {
      owner = "authelia-main";
      mode = "0400";
    };
  };

  # ------------------------------------------------------------------ TLS
  # One certificate with every public name on it, HTTP-01 challenge — no DNS
  # provider token needed. Requires the router to forward 80 and 443 to this box
  # (Let's Encrypt always validates on port 80 for HTTP-01).
  security.acme = {
    acceptTerms = true;
    defaults.email = "top.adrian@outlook.com"; # Let's Encrypt contact
    certs."top-industries.org" = {
      domain = "tor.top-industries.org";
      listenHTTP = "80"; # standalone HTTP-01 listener on port 80
      extraDomainNames = [
        "auth.top-industries.org"
        "pi.top-industries.org"
        "cockpit.top-industries.org"
        "strata.top-industries.org"
      ];
      group = "caddy";
    };
  };

  # ------------------------------------------------------------------ Caddy
  services.caddy = {
    enable = true;

    # shared snippet, imported by every protected vhost
    extraConfig = ''
      (authelia) {
        forward_auth 127.0.0.1:9091 {
          uri /api/authz/forward-auth
          copy_headers Remote-User Remote-Groups Remote-Name Remote-Email
        }
      }
    '';

    # only the login portal itself is not behind auth
    virtualHosts."auth.top-industries.org" = {
      useACMEHost = "top-industries.org";
      extraConfig = "reverse_proxy 127.0.0.1:9091";
    };
  };

  # without /run/secrets it fails and retries; keep the console readable
  systemd.services.authelia-main.serviceConfig.RestartSec = lib.mkForce "10s";

  # ------------------------------------------------------------------ Authelia
  services.authelia.instances.main = {
    enable = true;

    secrets = {
      jwtSecretFile = config.sops.secrets."authelia/jwt".path;
      sessionSecretFile = config.sops.secrets."authelia/session".path;
      storageEncryptionKeyFile = config.sops.secrets."authelia/storage".path;
    };

    settings = {
      theme = "dark";

      server = {
        address = "tcp://127.0.0.1:9091";
        endpoints.authz."auth-request".implementation = "AuthRequest";
      };

      totp.issuer = "top-industries.org";

      authentication_backend.file.path = config.sops.secrets."authelia/users".path;

      access_control = {
        default_policy = "deny";
        rules = [
          {
            domain = "auth.top-industries.org";
            policy = "bypass";
          }
          {
            domain = "*.top-industries.org";
            policy = "two_factor";
          }
        ];
      };

      session.cookies = [
        {
          name = "authelia_session";
          domain = "top-industries.org";
          authelia_url = "https://auth.top-industries.org";
          default_redirection_url = "https://tor.top-industries.org"; # per cookie, not global
          same_site = "lax";
          inactivity = "1 hour";
          expiration = "24 hours";
          remember_me = "1 month";
        }
      ];

      regulation = {
        max_retries = 3;
        find_time = "2 minutes";
        ban_time = "5 minutes";
      };

      storage.local.path = "/var/lib/authelia-main/db.sqlite3";
      notifier.filesystem.filename = "/var/lib/authelia-main/notification.txt";
    };
  };
}
