# Mainframe on NixOS

One box next to the TV: **headless by default**, Steam Game Mode only when you start it.
Config lives in this git repo (flake), data lives on the SSDs.

---

## Hardware plan

| Slot | Device | Job |
|---|---|---|
| PCIe x16 | RTX 3060 #1 (12G) | gaming when in gaming mode, inference otherwise |
| PCIe x4 | RTX 3060 #2 (12G) | inference always; 4K transcode |
| iGPU (Vega) | — | 1080p transcode, console |

Two 3060s = 24 GB VRAM for inference. Card #2 is on an x4 slot: fine for inference, slower to
load models. 650 W PSU is enough (peak ~480 W); `nvidia-smi -pl 150` per card flattens the spikes
for ~5% throughput.

---

## Two modes

| Mode | State | GPU |
|---|---|---|
| **server** (default) | LLMs + media, no desktop process | both 3060s → llama-swap; #2 transcodes |
| **gaming** | Steam Game Mode on the TV | #1 → compositor + game; #2 keeps small models and transcode |

```bash
systemctl start greetd    # unload models from card #1, show Steam Game Mode
systemctl stop greetd     # end session; big models load again on demand
```

```nix
systemd.defaultUnit = "multi-user.target";

services.greetd.settings.initial_session = {
  user = "top";                                    # autologin
  command = "${config.programs.gamescope.package}/bin/gamescope -e --steam";
};

systemd.services.greetd = {
  preStart = ''
    ${pkgs.curl}/bin/curl -fsS -X POST http://127.0.0.1:8080/unload || true
  '';
  environment = { WLR_RENDERER_ALLOW_SOFTWARE = "1"; };   # only if needed on NVIDIA
};
```

**No Plasma.** Steam Game Mode is gamescope (a gamescope session compositor), not a desktop: no
KWin, no shell, no Plasma packages — 1.5 GB less install and a faster cold start. Rare desktop
duties (a browser, a file manager) are what `pichamber` and a laptop are for; if a full desktop is
ever wanted, it's one more greetd session entry, not a system change.

### Models while gaming

llama-swap cannot move a running model between cards, and it doesn't watch GPU availability — so
switching is **static config, no scripts**: declare two groups.

| Group | Cards | Behaviour |
|---|---|---|
| `big/*` — the 35B‑class models | both (`--split-mode layer`) | loaded in server mode; fails to load during a session (freed VRAM stays free) |
| `small/*` — one ~7–14B model | `CUDA_VISIBLE_DEVICES=1` | always available, including while gaming |

`POST /unload` before the session frees card #1; llama-swap keeps running and reloads `small/*`
on demand. Truly dynamic re-sharding would need a script watching the session — deliberately not
done.

---

## Media

- **4K: direct play first.** On a LAN a 4K HEVC file needs no transcode; only transcode when the
  client can't decode.
- **Two 4K transcodes at once → card #2 (NVENC).** Vega decodes 4K HEVC but encodes H.264 only and
  HDR tone-mapping is expensive; NVENC is a separate block, ~300 MB VRAM, no fight with inference.
- iGPU stays the 1080p fallback (and keeps working while a card is busy gaming).

4K120 over HDMI 2.1 needs `nvidia-drm.modeset=1` (default); HDR in gamescope is the one thing to
test on day one (`--hdr-enabled`, plus the TV's honest capabilities).

Peripherals: `hardware.steam-hardware.enable` (udev + uinput for Steam Input),
`hardware.bluetooth.enable` for the 8BitDo on Bluetooth, `hardware.xpadneo.enable` only if a pad
misbehaves. Audio goes out over HDMI to the TV/soundbar with no config — PipeWire finds the only
sink when the TV is on.

Non-Steam (torrented) games: installers through Lutris or `protontricks` into a Proton prefix,
then add the result to Steam — Steam shortcuts alone can't run a Windows installer.

---

## What runs where

Rule: **if nixpkgs has a service module, use it.** Containers only for software Nix can't own.

| Service | Form | Role | Public route |
|---|---|---|---|
| Caddy | host service | TLS + all routing | `:443` |
| Authelia | host service | login + TOTP | `auth.` |
| torsher | container | media server, own torrent client, 2 trackers as Torznab sources | `tor.` |
| llama-swap | container | GPU inference, both cards | internal |
| SearXNG | host service | web search for PiChamber | internal |
| PiChamber | host service (see below) | agent workspace — main tool | `pi.` |
| Cockpit | host service | admin UI — the control plane | `cockpit.` |
| Deadlook | container | test deploy | `strata.` |

Game Mode, only when started: `greetd` + gamescope + Steam.

```
Internet ──443──► Caddy ──forward_auth──► Authelia
   │
   ├─► torsher   (127.0.0.1:8081)
   ├─► pichamber (127.0.0.1:32145)
   ├─► cockpit   (127.0.0.1:9090)
   ├─► deadlook  (127.0.0.1:3000)
   └─► internal only: llama-swap, searxng
```

Caddy is the only public listener; everything else binds `127.0.0.1`. Firewall: 22/80/443.
No podman network: with Jackett gone, no container needs to talk to another one.

---

## Where everything lives

The data SSD stops being `/mnt/data` (that name means "temporary mount") and becomes `/srv` — data
served by this host — with two plainly named trees:

```
sda  /                         btrfs, snapshotted      OS, games, /home, service state
sdb  /srv                      ext4                    everything bulk
     ├── media/library           107G   torsher library
     ├── media/downloads         ~236G  torsher downloads
     └── llm/models  engines      197G  llama-swap
```

And state stays where NixOS services put it by default — no bind-mount layer:

| Kind of data | Where | Why |
|---|---|---|
| bulk (media, models, engines) | `/srv` | too big for the OS disk, read-mostly |
| container state (torsher, deadlook, pichamber) | `~/.local/state/<svc>` | rootless podman runs as you, so its state is yours |
| host-service state (caddy, authelia) | `/var/lib/<svc>` | what the nixpkgs modules already expect |
| dotfiles, repos, agent config | `/home/top` | |

Keeping state on `sda` removes an entire mechanism (five bind mounts, five ownership fixes). The
cost is that a reinstall loses it — and that is exactly a first-run wizard: torsher's two
Torznab sources, Authelia's user, PiChamber's device pairing. Ten minutes, once, in exchange for
one less thing that can be wrong forever.

### Files

One module owns one service: config, secret reference, state location, route.

```
nixos-mainframe/
├── flake.nix                     inputs, host wiring
├── hosts/mainframe/
│   ├── default.nix               boot, network, users, firewall, sshd
│   ├── hardware.nix              generated once, pinned
│   ├── disko.nix                 sda layout, sdb → /srv
│   ├── nvidia.nix                driver, CDI, modeset, power cap
│   └── modes.nix                 greetd, gamescope, unload hook
├── modules/
│   ├── ingress.nix               Caddy + ACME + Authelia
│   ├── ai.nix                    llama-swap, searxng, model groups
│   ├── media.nix                 torsher
│   ├── agents.nix                pichamber
│   └── ops.nix                   cockpit, deadlook, strata metrics
├── home/top.nix                  shell, git, ssh, steam library
└── secrets/secrets.yaml          one sops file
```

| Service | Defined in | State | Secret | Route |
|---|---|---|---|---|
| Caddy | `modules/ingress.nix` | `/var/lib/caddy` | Cloudflare token | every host |
| Authelia | `modules/ingress.nix` | `/var/lib/authelia-main` | JWT, storage key, users | `auth.` |
| torsher | `modules/media.nix` | `~/.local/state/torsher` + `/srv/media` | — | `tor.` |
| llama-swap | `modules/ai.nix` | `/srv/llm/{config,models,engines}` | — | internal |
| SearXNG | `modules/ai.nix` | none — stateless, `DynamicUser` | — | internal |
| PiChamber | `modules/agents.nix` | `~/.local/state/pichamber` + `~/.pi/agent` | env, SSH | `pi.` |
| Cockpit | `modules/ops.nix` | none | — | `cockpit.` |
| Deadlook | `modules/ops.nix` | `~/.local/state/deadlook` | `server.env` | `strata.` |
| Game Mode | `hosts/mainframe/modes.nix` | `~/.local/share/Steam` | — | — |

**The rule that makes it hold:** if a service writes anywhere except its row above, that's a bug
in the module, not a runtime quirk. Nothing is allowed to invent a path.

Example — torsher is its whole world in 20 lines: which image, which ports, which devices,
which data, and the route that reaches it:

```nix
# modules/media.nix
{ config, ... }:
{
  home-manager.users.top.virtualisation.quadlet.containers.torsher = {
    containerConfig = {
      image = "ghcr.io/konkentrate/torsher:beta";
      publishPorts = [ "127.0.0.1:8081:8080" ];        # loopback only
      devices = [ "/dev/dri" ];                        # iGPU transcode
      environments = {
        PUID = "1000"; PGID = "1000"; TZ = "Europe/Vienna";
        LIBRARY_PATH = "/media/library";
        DOWNLOADS_PATH = "/media/downloads/torsher";
      };
      volumes = [
        "/home/top/.local/state/torsher:/data:Z"       # its own state
        "/srv/media:/media:Z"                          # shared bulk data
      ];
    };
  };

  services.caddy.virtualHosts."tor.top-industries.org" = {
    useACMEHost = "top-industries.org";
    extraConfig = "import authelia\nreverse_proxy 127.0.0.1:8081";
  };
}
```

The port appears twice — once published, once proxied — and both are on the same screen. That is
the whole "manageable place" property: you can read a service's blast radius without leaving the
file, and removing the file removes every reference to it.

---

## Why so few containers

A container is not a cleanup mechanism. Measured on the box today: podman storage is **115 GB,
107 GB reclaimable (88 %)**, 104 images, **6 anonymous volumes**, **26 `.bak` quadlet files** —
that is the residue of services already removed.

NixOS splits files into three kinds:

| Kind | Lives in | Removed by |
|---|---|---|
| **Config** — units, users, `/etc`, firewall, routes | Nix store, `/etc` symlinks | deleting the module + `nixos-rebuild switch`, immediately |
| **Packages** | `/nix/store` | `nix-collect-garbage -d`, once old generations are gone |
| **State** — DBs, sessions, caches | a directory | **never automatic** — same as a container volume |

State is the only part nobody cleans up automatically — so each module names its state directory,
and removing a service is two auditable steps:

```bash
# 1. delete modules/<file>.nix + its import, then
nixos-rebuild switch --flake .#mainframe && nix-collect-garbage -d
# 2. the only data that ever existed for it
rm -rf ~/.local/state/<svc>          # container state
rm -rf /var/lib/<svc>                # host-service state
```

The old layout had the right instinct — everything under `~/Containers/<service>/` — but mixed
four things: config (`searxng/settings.yml`, 154 B), state (`authelia/db.sqlite3`,
`llama-swap/models/` 170 GB), secrets (`*.env`, `users_database.yml`) and build output
(`pi-web-builds/`, `release-assets/`). One module per service names all four in one file.

Exception: llama-swap's `config.yaml` is rewritten by your own tuning scripts
(`set-strata-args.py`, `set-prefill.py`) and gains/loses models constantly, so it is state on
`/srv/llm`, not Nix and not git.

### Remaining containers

| Container | Why not native | Exit path |
|---|---|---|
| llama-swap | CUDA runtime + prebuilt engine binaries (strata, flyx, basalt) with their own libs | package the Go binary, run engines in an FHS env |
| torsher | your app, needs libtorrent + ffmpeg | `bun2nix` + `mkDerivation` |
| Deadlook | your app | `bun2nix` or `dockerTools` |

---

## PiChamber: stock image, no build step

The original image existed because of four things. All four are solved without rebuilding:

| Needed | How |
|---|---|
| folder picker should start at the mounted tree | `HOME=/home/top` — Node's `os.homedir()` follows `$HOME`, so no patch to `routes.js` |
| chromium (in-app server browser) | mounted from nixpkgs at `/opt/extras`, found on `PATH` |
| bzip2 (STT model extraction) | same mount, statically linked, runs on the Debian base |
| nono sandbox CLI | off by default upstream; add it to the same mount if you enable sandboxing |

```nix
extras = pkgs.symlinkJoin {
  paths = [ pkgs.chromium pkgs.pkgsStatic.bzip2 ];
};
# image = ghcr.io/ryderasking/pichamber:1.1.3, autoUpdate = true
# volumes: ${extras}:/opt/extras:ro, /nix/store:/nix/store:ro
# env:     HOME=/home/top, PATH=/opt/extras/bin:$PATH
```

Consequence: **PiChamber updates with `podman auto-update`, like everything else.** No
Containerfile in git, no `podman build`, no version marker drifting from the running code.

The trade, stated honestly: the container now sees `/nix/store` read-only, and the injected
binaries are Nix builds running on a Debian base — that works because chromium's wrapper and
the static bzip2 carry their own paths. If the in-app browser turns out to need a different
sandbox setup, the fallback is the old custom image (`~/Containers/pichamber/Containerfile` is
still on the old disk) plus a weekly rebuild timer.

---

## Control plane

Everything on the box is a systemd unit — host services **and** quadlets
(`container-torsher.service`, `container-llama-swap.service`). That is the payoff of not
containerising everything: one interface controls all of it.

**Cockpit is that interface** (already routed at `cockpit.`, behind Authelia):

| Task | Where |
|---|---|
| is it up? | Services page, one list, filter `container-*` |
| stop / start / restart | the same row — no `systemctl` typing on a phone |
| why did it die? | journal per unit, same page |
| leftover images/volumes | Podman page (cockpit-podman) |
| disk, network, logs, files | Storage, Networking, Logs, Files pages |

Two caveats worth knowing:

- **Use the Services page, not the Podman page, for your containers.** They are rootless under
  `top`; cockpit-podman talks to the system podman socket, so the quadlets show up (correctly)
  as `container-*` units, not as entries in the Podman list.
- **"Update" is not a per-service action on NixOS.** The version *is* the flake. Service updates
  arrive with `system.autoUpgrade` (weekly) or `rebuild`; Cockpit restarts a unit to pick up a new
  generation, it never changes which version runs. That is the trade for reproducibility — and
  the reason there is no "update all" button worth having.

What this deliberately replaces: Glances (metrics), portainer-style container dashboards (there
are only three containers), and any "is my server alive" tab-hopping. One page, one login.

---

## Ingress

- One wildcard cert for `*.top-industries.org` (`security.acme` + Cloudflare DNS token).
- Routes are one `services.caddy.virtualHosts` attrset: adding a site is a commit, not a click.
- Authelia keeps 2FA on every public host. Five routes: `auth`, `tor`, `pi`, `cockpit`, `strata`.
  `pi.` is public — PiChamber has to work from anywhere.

---

## Storage

| Disk | Mount | Holds | On reinstall |
|---|---|---|---|
| sda 931G (btrfs, snapshots) | `/` | OS, `@home`, games, service state | wiped, rebuilt from the flake |
| sdb 938G (ext4) | `/srv` | `media/` (library, downloads) + `llm/` (models, engines) | remounted by UUID, never touched |

No backup system: nothing here is worth restoring. Media is re-acquirable, models re-download,
service databases rebuild from first login. **Git is the backup** — the flake is the only thing
that must survive a wiped disk.

Two consequences:

- **Bulk data stays out of btrfs snapshots** — models and media live on `/srv`, which is not
  snapshotted at all.
- **The secrets file must be decryptable after a wipe.** If the age identity is only the host SSH
  key, a reinstall generates a new key and `secrets.yaml` becomes undecryptable. Keep a
  passphrase-protected age key in your password manager as an additional recipient.

If an NVMe shows up cheaply, put models on it: a 40 GB model loads in ~10 s instead of ~80 s.

---

## Secrets

One `secrets.yaml`, sops-encrypted, decrypted to `/run/secrets` at activation. Recipients: the
host SSH key (convenience) + the passphrase age key (survives a wipe).

---

## Deploying and reinstalling

```mermaid
flowchart LR
  edit["edit flake"] --> check["nix flake check"]
  check --> vm["build-vm smoke test"]
  vm --> metal["nixos-rebuild switch"]
  metal --> gen["new generation"]
  gen -->|bad| roll["previous generation"]
```

| Path | Command | Touches |
|---|---|---|
| iterate | `nixos-rebuild switch --flake .#mainframe` | running system |
| from laptop | `nixos-rebuild switch --target-host top@mainframe --use-remote-sudo` | running system, built locally |
| reinstall | `nixos-anywhere --flake .#mainframe --generate-hardware-config nixos-generate-config ./hosts/mainframe/hardware.nix root@mainframe` | partitions `sda`, leaves `/srv` |

`nixos-anywhere` runs `disko` on the target over SSH, so "reinstall" is one command and the
data disk is safe because it is mounted by UUID. Rollback is picking the previous generation at
the bootloader — `systemd-boot` lists them.

Taken from the NixOS-as-a-server toolchain: **nixos-anywhere** (install), **deploy-rs/Colmena**
(skipped — one host, `--target-host` is enough), **binary caches / Cachix / Attic** (skipped —
Hydra already caches every package here; nothing custom is compiled). WireGuard is not needed
on this box at all — the router terminates it.

---

## Open questions

1. **Game Mode flavour** — plain `greetd` + `gamescope -e --steam` (fewer moving parts) or
   [Jovian-NixOS](https://github.com/Jovian-Experiments/Jovian-NixOS) for SteamOS parity (session
   lock, HDR polish)? Start with plain gamescope; Jovian if HDR/VRR fights back.
2. **Lutris vs protontricks** for the occasional torrented installer.

---

## Next steps

1. Answer the two questions → folded in.
2. Write `flake.nix`, `hosts/mainframe/`, `home/top.nix` for the services above.
3. `nixos-rebuild build-vm` to validate, then install alongside, then cut over.
