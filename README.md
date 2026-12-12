# nixos-mainframe

Mainframe as code: headless server, Steam Game Mode on demand, everything
declarative. Read [`ARCHITECTURE.md`](ARCHITECTURE.md) first — it is the design
and the rationale; this repo is its implementation.

```
flake.nix                    inputs + host wiring
hosts/mainframe/             this machine: boot, disks, GPU, modes, secrets
modules/                     one file per capability (ingress, ai, media, agents, ops)
home/top.nix                 user environment, shell aliases
secrets/                     one sops file + how to create it
```

## Services

| Service | Form | Route |
|---|---|---|
| Caddy + Authelia | host | `auth.`, everything else behind 2FA |
| torsher | container | `tor.` |
| llama-swap | container | internal |
| SearXNG | host | internal |
| PiChamber | container, stock image + `auto-update` | `pi.` |
| Cockpit **+ plugins** | host | `cockpit.` — the control plane: every unit, container, log |
| Deadlook | container | `strata.` |

## Before the first build

1. **Secrets:** follow `secrets/README.md` (age key + `secrets/secrets.yaml`).
2. **SSH key:** `hosts/mainframe/default.nix` → `openssh.authorizedKeys.keys`.
3. **ACME email:** `modules/ingress.nix` → `security.acme.defaults.email`.
4. **Git identity:** `home/top.nix`.
6. **Data prep** (one-time, on the old system):
   ```bash
   # models + engines off the OS disk
   sudo mkdir -p /srv/llm
   rsync -a --info=progress2 ~/Containers/llama-swap/{models,engines} /srv/llm/
   cp data/llama-swap/config.yaml /srv/llm/config.yaml
   # media already at /srv/media/library and /srv/media/downloads/torsher
   ```

## Validate before touching metal

```bash
nix flake check
nixos-rebuild build-vm --flake .#mainframe
```

## Deploy

Three paths, in increasing order of commitment.

```bash
# 0. from the box itself (or via SSH)
sudo nixos-rebuild switch --flake .#mainframe

# 1. from another machine, over SSH, keeping the local build
nixos-rebuild switch --flake .#mainframe \
  --target-host top@mainframe --use-remote-sudo --build-host localhost

# 2. install / reinstall over SSH, partitioning included (this WIPES sda)
nixos-anywhere --flake .#mainframe \
  --generate-hardware-config nixos-generate-config ./hosts/mainframe/hardware.nix \
  root@mainframe
```

`nixos-anywhere` (from the NixOS-as-a-server toolchain) runs `disko` on the target, so a
reinstall is one command from a laptop — that is what makes the "reinstall in under an hour"
goal real rather than aspirational. `/srv` is untouched because it is mounted by UUID, not
partitioned by disko.

## TODO

**Values only you can fill**

- [ ] SSH public key(s) → `hosts/mainframe/default.nix`
- [ ] ACME email → `modules/ingress.nix`
- [ ] git identity → `home/top.nix`
- [ ] age key: generate, put the public key in `.sops.yaml`, copy the private key to
      `/var/lib/sops-nix/key.txt`, keep a copy in your password manager
- [ ] `secrets/secrets.yaml` with: `cloudflare/dns-token`, `authelia/jwt`,
      `authelia/storage`, `authelia/users`, `searx/env`, `pichamber/env`,
      `deadlook/env`

**One-time setup on the new system (starting from zero, nothing migrated)**

- [ ] re-fetch models and the engine builds into `/srv/llm/{models,engines}`
- [ ] write `/srv/llm/config.yaml` (big/* on both cards, small/* pinned with `CUDA_VISIBLE_DEVICES=1`)

**Verify on the first real build (expected fixes)**

- [ ] `hardware.xpadneo.enable` exists — drop the line if not
- [ ] Authelia settings schema matches the packaged version (yours is v4.38-era)
- [ ] gamescope command and `WLR_DRM_DEVICES` (iGPU vs 3060)
- [ ] rootless CDI: `podman run --rm --device nvidia.com/gpu=all … nvidia-smi` as `top`
- [ ] SearXNG `@SEARX_SECRET_KEY@` substitution
- [ ] torsher `TRUST_PROXY` value

## Daily use

```bash
rebuild          # sudo nixos-rebuild switch --flake ~/Projects/nixos-mainframe#mainframe
gaming           # systemctl start greetd   → Steam Game Mode on the TV
server           # systemctl stop greetd    → models come back on demand
q                # status of all quadlet containers
```
