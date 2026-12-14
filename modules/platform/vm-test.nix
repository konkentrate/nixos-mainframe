# Test the whole config in QEMU before touching the disk.
#
#   nix build .#nixosConfigurations.mainframe.config.system.build.vm
#   ./result/bin/run-Mainframe-vm -nographic
#
# Ports from the LAN: ssh :2222, cockpit :9091, https :10443.
{ config, lib, ... }:

{
  virtualisation.vmVariant = {
    # Home Manager's activation hogs the user manager for minutes in QEMU,
    # which makes logins (console and SSH) hang. Run it by hand instead:
    #   sudo systemctl start home-manager-top
    systemd.services.home-manager-top.wantedBy = lib.mkForce [ ];

    virtualisation = {
      graphics = false;
      memorySize = 4096;
      diskSize = 40960; # container images need room
      forwardPorts = [
        { from = "host"; host.port = 2222; guest.port = 22; }
        { from = "host"; host.port = 9091; guest.port = 9090; }
        { from = "host"; host.port = 10443; guest.port = 443; }
      ];
    };
  };
}
