# Opt-in modules. Uncomment a line, rebuild, done.
# The base host (below) is boot + network + sshd + podman: nothing else runs.
{
  imports = [
    # ./nvidia.nix       # NVIDIA drivers + CDI — required by ./ai.nix
    # ./gaming.nix       # Steam Game Mode, gamescope, controllers
    # ./ingress.nix      # Caddy + Authelia (2FA for the public hostnames)
    # ./ai.nix           # llama-swap (GPU inference) + SearXNG
    # ./media.nix        # torsher (media server)
    # ./agents.nix       # PiChamber
    # ./ops.nix          # Cockpit + Deadlook
    # ./snapshots.nix    # btrfs snapshots + monthly scrub
    # ./secrets-prompt.nix  # ask for the sops key on tty1 at first boot
    # ./vm-test.nix      # QEMU test-VM settings (ssh :2222, cockpit :9091)
  ];
}
