# Platform block: things the services depend on, not services themselves.
{
  imports = [
    ./nvidia.nix     # driver + CDI — required by ./ai/inference.nix
    ./snapshots.nix  # btrfs snapshots + monthly scrub
    ./vm-test.nix    # QEMU test-VM ports/memory (no effect on metal)
  ];
}
