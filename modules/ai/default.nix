# AI block: local inference, search, and the workspace that uses both.
# Comment a line to drop that piece; the rest keeps working.
{
  imports = [
    ./inference.nix   # llama-swap (needs ../platform/nvidia.nix)
    ./search.nix      # SearXNG
    ./workspace.nix   # PiChamber
  ];
}
