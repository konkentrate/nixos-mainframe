# Secrets (sops + age)

One file: `secrets/secrets.yaml`, encrypted for the age key in `../.sops.yaml`.
Runtime copies appear in `/run/secrets/*` at activation; Nix only ever sees the path.

## One-time setup

```bash
age-keygen -o ~/age-mainframe.txt        # note the public key
# put the public key into .sops.yaml (&mainframe)
sudo mkdir -p /var/lib/sops-nix
sudo cp ~/age-mainframe.txt /var/lib/sops-nix/key.txt
sudo chmod 600 /var/lib/sops-nix/key.txt

sops secrets/secrets.yaml                # opens $EDITOR on an empty doc
```

Keep `age-mainframe.txt` in your password manager. It is the only thing that
cannot be regenerated after a reinstall.

## Keys this flake expects

```yaml
cloudflare/dns-token: "<Cloudflare API token with Zone:DNS:Edit>"

authelia/jwt: |          # 64 hex chars
authelia/storage: |      # 64 hex chars
authelia/users: |        # contents of authelia users_database.yml
searx/env: |
  SEARX_SECRET_KEY=<32+ random chars>
pichamber/env: |
  PICHAMBER_...=...
deadlook/env: |
  ...=...
```

Generate the random ones with `openssl rand -hex 32`.

Migrating existing values: the current host keeps them in
`~/Containers/litellm/litellm.env`, `~/Containers/llama-swap/secrets.env`,
`~/Containers/pichamber/pichamber.env`, `~/.config/deadlook/server.env`,
`~/Containers/authelia/config/users_database.yml`.
