#!/usr/bin/env bash
# Build + boot the test VM and install the sops key, in one command.
#
#   SOPS_KEY=~/age-mainframe.txt ./scripts/vm.sh          # key from your password manager
#   SOPS_KEY=~/age-mainframe.txt ./scripts/vm.sh --fresh   # wipe the VM disk first
#
# Everything lives in $VM_DIR (default ~/vm-test): result symlink, disk, console log.
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
vm_dir="${VM_DIR:-$HOME/vm-test}"
keyfile="${SOPS_KEY:-}"
pass="${VM_PASS:-changeme}"
port="${VM_PORT:-2222}"
fresh=0
[ "${1:-}" = "--fresh" ] && fresh=1

command -v qemu-system-x86_64 >/dev/null || { echo "qemu missing (nix build brings its own — this check is only informational)"; }
[ -z "$keyfile" ] || [ -f "$keyfile" ] || { echo "no key at $keyfile" >&2; exit 1; }

askpass="$(mktemp)"; printf '#!/bin/sh\necho %s\n' "$pass" >"$askpass"; chmod 700 "$askpass"
trap 'rm -f "$askpass"' EXIT
export SSH_ASKPASS="$askpass" SSH_ASKPASS_REQUIRE=force

vmssh() { setsid -w ssh -p "$port" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null \
                    -o ConnectTimeout=5 -o LogLevel=ERROR top@127.0.0.1 "$@"; }

mkdir -p "$vm_dir"; cd "$vm_dir"

echo "==> building"
nix build --out-link result "path:$repo#nixosConfigurations.mainframe.config.system.build.vm" -L

pkill -x qemu-system-x86_64 2>/dev/null || true
sleep 1
[ "$fresh" = 1 ] && rm -f Mainframe.qcow2
ssh-keygen -R "[127.0.0.1]:$port" >/dev/null 2>&1 || true

echo "==> booting (console in $vm_dir/console.log)"
nohup ./result/bin/run-Mainframe-vm -nographic >console.log 2>&1 &
echo $! >vm.pid

echo -n "==> waiting for ssh"
for _ in $(seq 1 90); do
  if vmssh true 2>/dev/null; then echo " up"; break; fi
  echo -n "."; sleep 2
done

if [ -n "$keyfile" ]; then
  echo "==> installing the key you provided"
  local_fp="$(nix shell nixpkgs#age -c age-keygen -y "$keyfile" 2>/dev/null || echo BAD-KEY)"
  cat "$keyfile" | vmssh 'cat > ~/age-mainframe.txt && chmod 600 ~/age-mainframe.txt'
  remote_fp="$(vmssh 'nix shell nixpkgs#age -c age-keygen -y ~/age-mainframe.txt' 2>/dev/null || echo MISSING)"
  [ "$local_fp" = "$remote_fp" ] || { echo "key copy mangled: $local_fp vs $remote_fp" >&2; exit 1; }
  echo "    key ok: ${local_fp:0:30}…"
  vmssh "echo $pass | sudo -S mainframe-secrets ~/age-mainframe.txt" 2>&1 | sed -E 's/^\[sudo\] .*//' || true
else
  echo "==> this machine's generated recipient (add to .sops.yaml):"
  vmssh "echo $pass | sudo -S journalctl -u sops-keygen --no-pager 2>/dev/null | grep -oE 'age1[a-z0-9]+' | tail -1" 2>/dev/null | sed 's/^/    /'
  echo "    then: sops updatekeys secrets/secrets.yaml && rebuild"
fi

echo
echo "==> status"
vmssh "echo $pass | sudo -S systemctl is-active sops-install-secrets authelia-main caddy searx 2>/dev/null; echo '--- /run/secrets'; echo $pass | sudo -S ls -1 /run/secrets 2>/dev/null" 2>&1 | grep -vE '^\[sudo\]'

echo
echo "ssh:  ssh -p $port top@127.0.0.1   (password: $pass)"
echo "log:  tail -f $vm_dir/console.log"
echo "stop: kill \$(cat $vm_dir/vm.pid)"
