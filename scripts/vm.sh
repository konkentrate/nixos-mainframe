#!/usr/bin/env bash
# Build + boot the test VM in one command.
#
#   ./scripts/vm.sh            # boot, reusing the disk
#   ./scripts/vm.sh --fresh    # wipe the disk => secrets are regenerated
#
# Everything lives in $VM_DIR (default ~/vm-test): result symlink, disk, console log.
# Secrets are generated inside the VM on first boot; they are printed at the end.
set -euo pipefail

repo="$(cd "$(dirname "$0")/.." && pwd)"
vm_dir="${VM_DIR:-$HOME/vm-test}"
pass="${VM_PASS:-changeme}"
port="${VM_PORT:-2222}"
fresh=0
[ "${1:-}" = "--fresh" ] && fresh=1

command -v qemu-system-x86_64 >/dev/null || { echo "qemu missing (nix build brings its own — this check is only informational)"; }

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

echo -n "==> waiting for first-boot secrets"
for _ in $(seq 1 60); do
  state="$(vmssh "echo $pass | sudo -S systemctl is-active mainframe-secrets 2>/dev/null" | tr -d '[:space:]')"
  if [ "$state" = "active" ]; then echo " done"; break; fi
  if [ "$state" = "failed" ]; then
    echo " FAILED"
    vmssh "echo $pass | sudo -S journalctl -u mainframe-secrets -n 10 --no-pager 2>/dev/null | tail -6" || true
    break
  fi
  echo -n "."; sleep 2
done || true

echo "==> first-boot credentials (also in /root/mainframe-credentials.txt)"
vmssh "echo $pass | sudo -S cat /root/mainframe-credentials.txt 2>/dev/null" | sed 's/^/    /' || true

echo
echo "==> status"
vmssh "echo $pass | sudo -S systemctl is-active mainframe-secrets authelia-main caddy searx 2>/dev/null; echo '--- /var/lib/secrets'; echo $pass | sudo -S ls -1 /var/lib/secrets 2>/dev/null" 2>&1 | grep -vE '^\[sudo\]'

echo
echo "ssh:  ssh -p $port top@127.0.0.1   (password: $pass)"
echo "log:  tail -f $vm_dir/console.log"
echo "stop: kill \$(cat $vm_dir/vm.pid)"
