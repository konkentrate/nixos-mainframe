# Architecture

One box next to the TV. Headless by default; Steam Game Mode only when started.
Config lives in git, data lives on the second disk.

## Principles

1. **Base is boring.** Boot, network, SSH, podman. Services are opt-in modules.
2. **One module = one service.** Config, secret, route and state directory in the same file, so
   deleting the file deletes the service.
3. **nixpkgs modules before containers.** Containers only where Nix cannot own the software.
4. **Rootless podman, uid 1000.** Containers publish to `127.0.0.1`; nothing binds publicly.
5. **State on disk, secrets in sops, config in git.** Nothing in between.

## Hardware

| | |
|---|---|
| CPU / RAM | Ryzen 5 5600G · 46 GiB · zram swap |
| GPU #0 | RTX 3060 12G — console/games, inference when idle |
| GPU #1 | RTX 3060 12G — inference always, NVENC transcode (addressed by UUID) |
| iGPU | Vega — console, 1080p transcode |
| Disks | Samsung 860 EVO (btrfs, OS) · Intenso SSD (ext4, `/srv`) |

Devices are referenced by `by-id` (disks) and UUID (GPUs), never `/dev/sda` or card index —
the two disks already swapped names once without anything breaking.

## Layers

| Layer | Where | Removed by |
|---|---|---|
| Config (units, users, `/etc`, firewall) | Nix store | deleting the module + rebuild |
| Packages | `/nix/store` | `nix-collect-garbage -d` |
| State (DBs, caches) | `~/.local/state/*`, `/var/lib/*` | you, manually — by design |
| Secrets (encrypted) | `secrets/secrets.yaml` | deleting the entry |

## Storage

| Disk | Mount | Holds | On reinstall |
|---|---|---|---|
| sda 931G btrfs | `/` | OS, `/home`, service state, games | wiped, rebuilt from the flake |
| sdb 938G ext4 | `/srv` | `media/` (library, downloads), `llm/` (models, engines) | remounted by UUID, untouched |

No backups: nothing here is worth restoring. **Git is the backup.**

Exception: the sops key (`~/.ssh/sops-mainframe`) cannot be regenerated — keep a copy in your
password manager or the encrypted secrets are lost forever.

## Blocks

```
platform   nvidia · snapshots · vm-test
edge       caddy · authelia
ai         inference (llama-swap) · search (SearXNG) · workspace (PiChamber)
media      torsher
ops        cockpit · deadlock
gaming     greetd · gamescope · steam (off)
```

A block is a directory whose `default.nix` imports its pieces; a piece is one file that owns
its config, secret, route and state. Enabling/disabling happens only in import lists — there
is no separate enable-flag machinery to learn, and forgetting to disable a piece is visible
as one commented line.

## Services (when their block is enabled)

| Service | Form | Route |
|---|---|---|
| Caddy | host | `:443` — the only public listener |
| Authelia | host | `auth.` — 2FA in front of every hostname |
| torsher | container | `tor.` — media, own torrent client |
| llama-swap | container | internal — GPU inference, both 3060s (card #1 also NVENC) |
| SearXNG | host | internal — search for PiChamber |
| PiChamber | container | `pi.` — the agent workspace |
| Cockpit | host | `cockpit.` — control plane: every unit, log, container |
| Deadlook | container | `strata.` — test deploy |

Modes: `systemctl start greetd` unloads llama-swap's models, starts gamescope + Steam on the TV;
`systemctl stop greetd` ends the session and models reload on demand.

## Decisions worth remembering

- **No NPM.** Caddy, with routes and certificates as Nix code.
- **No LiteLLM/Postgres/Redis.** One API surface was not worth five moving parts.
- **No Jellyfin, no qBittorrent, no Jackett.** torsher does media and torrents; two trackers are
  added directly as Torznab sources.
- **No Plasma.** Game Mode is a gamescope session; a desktop is not installed at all.
- **No backup stack, no monitoring stack, no VPN.** The router handles the VPN; failures are seen
  through Cockpit or SSH.

## Deliberately small

The whole base system is ~6 files. Everything else is a line you uncomment. If a service stops
earning its keep, delete its module, `rm -rf` its state directory, and the box is back to base.
