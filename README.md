# nixos-mainframe

Mainframe as code: a headless NixOS server. The base system is just **boot + network + SSH +
podman** — every service is an opt-in module you uncomment when you want it.

```
flake.nix                     inputs: nixpkgs, home-manager, disko, quadlet-nix
hosts/mainframe/
  default.nix                 base host: nix, boot, firewall, sshd, user, podman
  hardware.nix                /srv mount, microcode, initrd modules
  disko.nix                   sda layout (DESTRUCTIVE, install only)
modules/
  default.nix                 the block list — comment a block to drop a capability
  platform/                   nvidia + CDI · btrfs snapshots · test-VM settings
  edge/                       Caddy + Authelia (TLS, 2FA, every route)
  ai/                         llama-swap · SearXNG · PiChamber  ← one block
    inference.nix               llama-swap on both 3060s
    search.nix                  SearXNG
    workspace.nix               PiChamber
  media/                      torsher
  ops/                        Cockpit · Deadlock
  gaming.nix                  Steam Game Mode, gamescope, controllers (off for now)
  secrets.nix                 first-boot secret generation (imported by the host)
home/top.nix                  shell, git, packages
```

Three levels, all the same mechanic — a list of imports:

```nix
# modules/default.nix  → which capabilities this machine has
imports = [ ./platform ./edge ./ai ./media ./ops ];

# modules/ai/default.nix  → which pieces of the AI block
imports = [ ./inference.nix ./search.nix ./workspace.nix ];
```

Comment a line, rebuild, that piece is gone. Each leaf module owns its own config, its
secret reference, its route and its state directory — so "remove llama-swap" is one line
here plus `rm -rf /srv/llm`.

## Install

```bash
# 1. test in a VM first (needs KVM)
nix build .#nixosConfigurations.mainframe.config.system.build.vm
./result/bin/run-Mainframe-vm -nographic      # login: root, empty password

# 2. install over SSH: WIPES sda, leaves /srv untouched
nixos-anywhere --flake .#mainframe --generate-hardware-config \
  nixos-generate-config ./hosts/mainframe/hardware.nix root@mainframe

# 3. or, after the install, from your laptop (no repo needed on the server)
nixos-rebuild switch --flake .#mainframe \
  --target-host top@mainframe --use-remote-sudo --build-host localhost
```

## Enabling a service

Uncomment one line in `modules/default.nix`, then rebuild:

```nix
imports = [
  ./nvidia.nix     # ai.nix needs this
  ./ingress.nix
  ./ai.nix
];
```

Each module is self-contained: its config, its secret, its route and its state directory are in
that one file. Removing the line removes the service; what remains is its state directory.

## Secrets

**Nothing to set up.** On first boot `mainframe-secrets` (a oneshot in
`modules/secrets.nix`) generates every secret on the machine and writes:

| What | Where |
|---|---|
| Authelia JWT / session / storage keys, users db (argon2) | `/var/lib/secrets/authelia/` |
| SearXNG key, PiChamber password, Deadlock id, llama-swap key | `/var/lib/secrets/*.env` |
| **Readable credentials** (Authelia + PiChamber passwords) | `/root/mainframe-credentials.txt`, also printed on the console |

```bash
sudo cat /root/mainframe-credentials.txt        # after first boot
sudo ls /var/lib/secrets
```

Nothing is encrypted or committed, no key is transferred, and no service can start
before its secret exists (the unit is ordered before them).

**Backup** = copy `/root/mainframe-credentials.txt` and `/var/lib/secrets`. A reinstall
generates fresh secrets — new passwords, new keys — which is fine as long as you update
whatever talks to the machine (PiChamber bookmarks, Deadlock account id).

Want them in git later? That's when sops-nix or agenix earns its place; until then this
is one less moving part.

## First boot

```bash
passwd                                   # bootstrap password is "changeme"
sudo cat /root/mainframe-credentials.txt # Authelia + PiChamber passwords
sudo systemctl --failed                  # expect only hardware-specific failures
```

Then per service: torsher → add trackers in its setup; llama-swap → write
`/srv/llm/config.yaml` and fetch models/engines into `/srv/llm/{models,engines}`.

## Daily

```bash
rebuild     # sudo nixos-rebuild switch --flake ~/Projects/nixos-mainframe#mainframe
gaming      # systemctl start greetd  (Steam Game Mode)
server      # systemctl stop greetd
q           # systemctl --user status 'container-*'
```

## When something is broken

```bash
systemctl --failed
systemctl --user --failed
journalctl -u <unit> -n 50 --no-pager
```

Validating a service's config without booting anything (works for Authelia, Caddy, SearXNG):

```bash
SYS=$(nix build --no-link --print-out-paths .#nixosConfigurations.mainframe.config.system.build.toplevel)
grep ExecStart $SYS/etc/systemd/system/authelia-main.service     # → the generated config path
# run that binary with dummy secret files in AUTHELIA_*_FILE and watch it start
```

Known first-boot quirks: `home-manager-top` can hit its 90 s timeout (raise
`TimeoutStartSec`), NVIDIA CDI needs the driver loaded, and Caddy needs ports 80/443 forwarded
for certificates.
