# Blocks, top to bottom. Comment a block to remove that capability entirely;
# comment lines inside a block to remove one piece of it.
{
  imports = [
    ./platform   # nvidia drivers + CDI, btrfs snapshots, test-VM settings
    ./edge       # Caddy + Authelia (TLS, 2FA, routing)
    ./ai         # llama-swap · SearXNG · PiChamber
    ./media      # torsher
    ./ops        # Cockpit · Deadlock
    # ./gaming   # Steam Game Mode, gamescope, controllers — off until the TV exists
  ];
}
