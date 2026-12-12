# nixos-mainframe

Mainframe as code: a headless NixOS server. The base system is just **boot + network + SSH +
podman** — every service is an opt-in module you uncomment when you want it.

```
flake.nix                     inputs: nixpkgs, home-manager, sops-nix, disko, quadlet-nix
hosts/mainframe/
  default.nix                 base host: nix, boot, firewall, sshd, user, podman, sops
  hardware.nix                /srv mount, microcode, initrd modules
  disko.nix                   sda layout (DESTRUCTIVE, install only)
modules/                      opt-in — nothing here is imported by default
  nvidia.nix                  NVIDIA drivers + CDI          (needed by ai.nix)
  gaming.nix                  Steam Game Mode, gamescope, controllers
  ingress.nix                 Caddy + Authelia (2FA, TLS)
  ai.nix                      llama-swap (GPU inference) + SearXNG
  media.nix                   torsher
  agents.nix                  PiChamber
  ops.nix                     Cockpit + Deadlook
  snapshots.nix               btrfs snapshots + monthly scrub
  vm-test.nix                 QEMU test-VM ports/memory
home/top.nix                  shell, git, packages
secrets/secrets.yaml          sops-encrypted secrets
```

## Install

```bash
# 1. test in a VM first (needs KVM)
nix build .#nixosConfigurations.mainframe.config.system.build.vm
./result/bin/run-Mainframe-vm -nographic      # login: root, empty password

# 2. install over SSH: WIPES sda, leaves /srv untouched
nixos-anywhere --flake .#mainframe --generate-hardware-config \
  nixos-generate-config ./hosts/mainframe/hardware.nix root@mainframe

# 3. or from the box itself
sudo nixos-rebuild switch --flake .#mainframe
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
