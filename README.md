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

`sops-nix`, one file: `secrets/secrets.yaml`, encrypted to `~/.ssh/sops-mainframe` — an SSH key
used as an age identity. Decrypted at boot into `/run/secrets/*`.

```bash
sops secrets/secrets.yaml          # edit
sops -d secrets/secrets.yaml       # inspect
```

**Keep a copy of that key outside the machine.** It cannot be regenerated; without it the
encrypted secrets are unrecoverable.

### The key

One file: `age-mainframe.txt`, a native age key. Its public half is the recipient in `.sops.yaml`;
the private half decrypts `secrets/secrets.yaml`. Keep it in your password manager — it
cannot be regenerated.

**Fresh start / rotation** (from scratch, on your machine):

```bash
age-keygen -o ~/age-mainframe.txt        # classic X25519: add -pq=false if your age is PQ
grep 'public key' ~/age-mainframe.txt     # paste into .sops.yaml
sops updatekeys secrets/secrets.yaml     # re-encrypt to the new recipient
```

**Test VM** — one command does build, boot, key install and verification:

```bash
SOPS_KEY=~/age-mainframe.txt ./scripts/vm.sh
```

**Real machine** — seed it at install time, so the first boot already has secrets:

```bash
mkdir -p seed/home/top/.config/sops/age && cp ~/age-mainframe.txt seed/home/top/.config/sops/age/keys.txt && chmod 600 seed/home/top/.config/sops/age/keys.txt
nixos-anywhere --flake .#mainframe --extra-files ./seed ... root@mainframe
```

or install it after boot, in one command that verifies the key is the right one:

```bash
sudo mainframe-secrets                    # paste, Ctrl-D
sudo mainframe-secrets /tmp/sops-mainframe
sudo mainframe-secrets --force            # replace a wrong key
```

### If services were already failing

```bash
sudo systemctl restart searx-init authelia-main
systemctl --user restart deadlook pichamber      # as top, XDG_RUNTIME_DIR=/run/user/1000
```

## First boot

```bash
passwd                    # bootstrap password is "changeme"
```

Then install the sops key — `sudo mainframe-secrets` (prompted by the login motd) or seed it
during the install, see [Secrets](#secrets). Until then, every service that reads a secret fails.

Then per service: torsher → add trackers in its setup; llama-swap → write `/srv/llm/config.yaml`
and fetch models/engines into `/srv/llm/{models,engines}`.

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
