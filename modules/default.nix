# The block list. Everything is off for the first install (stage 0): a plain
# NixOS host — boot, network, sshd, user, podman — with our correct disk layout.
#
# Add blocks one at a time, testing after each:
#   sudo nixos-rebuild switch --flake .#mainframe --target-host top@mainframe --use-remote-sudo
#
#   ./platform   nvidia driver+CDI · btrfs snapshots · test-VM settings
#   ./edge       Caddy + Authelia (TLS, 2FA, routes)
#   ./ai         llama-swap · SearXNG · PiChamber   (needs ./platform)
#   ./media      torsher
#   ./ops        Cockpit · Deadlock
#   ./gaming     Steam Game Mode, gamescope, controllers
{
  imports = [
    # ./platform
    # ./edge
    # ./ai
    # ./media
    # ./ops
    # ./gaming.nix
  ];
}
