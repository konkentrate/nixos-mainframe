# First-boot secret generation. No sops, no keys, nothing to transfer.
#
# On first boot this creates /var/lib/secrets/* with fresh random values, wires
# every service to those files, and writes readable credentials to
# /root/mainframe-credentials.txt (also printed to the console/journal).
#
# Backup = copy /root/mainframe-credentials.txt and /var/lib/secrets.
{ config, pkgs, ... }:

{
  systemd.services.mainframe-secrets = {
    description = "Generate this machine's secrets (first boot only)";
    wantedBy = [ "multi-user.target" ];
    before = [ "multi-user.target" ];
    unitConfig.ConditionPathExists = "!/var/lib/secrets/.ready";
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      UMask = "0077";
    };
    script = ''
      set -eu
      S=/var/lib/secrets
      install -d -m 0755 "$S"          # services must traverse this
      install -d -m 0750 "$S/authelia"
      rnd() { ${pkgs.openssl}/bin/openssl rand -hex 32; }
      pass() { ${pkgs.openssl}/bin/openssl rand -base64 24 | tr -d '/+=' | cut -c1-20; }

      JWT=$(rnd); SESSION=$(rnd); STORAGE=$(rnd)
      AHPASS=$(pass)
      PICPASS=$(pass)
      SEARX=$(rnd)
      DEAD=$(rnd | cut -c1-16)
      LLAMA=$(rnd)

      printf '%s' "$JWT" > "$S/authelia/jwt"
      printf '%s' "$SESSION" > "$S/authelia/session"
      printf '%s' "$STORAGE" > "$S/authelia/storage"

      HASH=$(${pkgs.authelia}/bin/authelia crypto hash generate argon2 --password "$AHPASS" \
             | grep -o '\$argon2id\$[^ ]*' | head -1)
      cat > "$S/authelia/users.yml" <<EOF
users:
  admin:
    disabled: false
    displayname: admin
    password: "$HASH"
    email: admin@top-industries.org
    groups:
      - admins
EOF

      printf 'SEARX_SECRET_KEY=%s\n'     "$SEARX"   > "$S/searx.env"
      printf 'PICHAMBER_UI_PASSWORD=%s\n' "$PICPASS" > "$S/pichamber.env"
      printf 'DEFAULT_ACCOUNT_ID=%s\n'    "$DEAD"    > "$S/deadlock.env"
      printf 'LLAMAMPERE_API_KEY=%s\n'    "$LLAMA"   > "$S/llama-swap.env"

      # per consumer: authelia reads its own files, rootless podman reads env files as top
      chmod 600 "$S"/authelia/* "$S"/*.env
      chown -R authelia-main: "$S"/authelia
      chown top: "$S"/*.env

      cat > /root/mainframe-credentials.txt <<EOF
Mainframe credentials (generated on first boot)

Authelia user:      admin
Authelia password:  $AHPASS
PiChamber password: $PICPASS
Deadlock account:   $DEAD

Machine secrets:    /var/lib/secrets/
Back these up:      /root/mainframe-credentials.txt + /var/lib/secrets
EOF
      chmod 600 /root/mainframe-credentials.txt

      # Pi: logins, model choices and extensions are yours — but two things are
      # stable facts of this box, so they are seeded once and never touched again.
      PI=/home/top/.pi/agent
      install -d -o top -g users -m 0755 "$PI"

      # 1. web search talks to the host-side SearXNG
      if [ ! -e "$PI/web-search.json" ]; then
        install -o top -g users -m 0644 ${./pi-web-search.json} "$PI/web-search.json"
      fi

      # 2. llama-swap is always here, and speaks the OpenAI API
      if [ ! -e "$PI/auth.json" ]; then
        cat > "$PI/auth.json" <<EOF
{
  "openai": {
    "type": "api_key",
    "key": "$LLAMA",
    "env": {
      "OPENAI_BASE_URL": "http://host.containers.internal:8080/v1"
    }
  }
}
EOF
        chown top:users "$PI/auth.json"; chmod 600 "$PI/auth.json"
      fi

      touch "$S/.ready"

      echo "=== credentials generated ==="
      cat /root/mainframe-credentials.txt
    '';
  };

  # anything that reads a secret must come after generation
  systemd.services.authelia-main.after = [ "mainframe-secrets.service" ];
  systemd.services.searx-init.after = [ "mainframe-secrets.service" ];
  systemd.services.searx.after = [ "mainframe-secrets.service" ];
}
