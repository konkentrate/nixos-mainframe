# Platform block: things the services depend on, not services themselves.
{
  imports = [
    ./nvidia.nix     # driver + CDI — required by ./ai/inference.nix
    ./btrfs.nix      # monthly btrfs scrub (no snapshots — see file header)
    ./vm-test.nix    # QEMU test-VM ports/memory (no effect on metal)
  ];
}
