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

Each machine generates its own age key at first boot (`sops-keygen`), and logs its **public** half:

```bash
journalctl -u sops-keygen --no-pager | grep age1
```

Add that line to `.sops.yaml`, then re-encrypt from the machine that holds the old key:

```bash
sops updatekeys secrets/secrets.yaml
```

First boot therefore goes: boot → read one line → update `.sops.yaml` → rebuild. No private key ever
leaves the machine it belongs to.

**Do back up the private key once**, or a dead disk means unrecoverable secrets:

```bash
sudo cat /var/lib/sops-nix/key.txt      # store this in your password manager
```

Bringing an existing key instead (VM only, or a rebuild of the same host):

```bash
SOPS_KEY=~/age-mainframe.txt ./scripts/vm.sh     # VM, one command
sudo mainframe-secrets /tmp/age-mainframe.txt    # any machine
sudo mainframe-secrets --show                    # print this machine's recipient
```

**Real machine**, unattended: seed the key at install time so first boot already has secrets:

```bash
mkdir -p seed/var/lib/sops-nix
cp ~/age-mainframe.txt seed/var/lib/sops-nix/key.txt
chmod 600 seed/var/lib/sops-nix/key.txt
nixos-anywhere --flake .#mainframe --extra-files ./seed ... root@mainframe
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
