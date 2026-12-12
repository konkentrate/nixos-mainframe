# Machine-specific facts. Disk layout lives in disko.nix.
#
# `nixos-generate-config` cannot run on a foreign distro here (btrfs subvolume
# probe needs a NixOS/btrfs-progs pairing), so this is written by hand from the
# hardware. After the first NixOS boot you can regenerate and diff it:
#   sudo nixos-generate-config --show-hardware-config > /tmp/hw.nix
{ config, lib, pkgs, ... }:

{
  # SATA SSD root + USB installer support in the initrd
  boot.initrd.availableKernelModules = [
    "xhci_pci"
    "ahci"
    "sd_mod"
    "usbhid"
    "usb_storage"
    "sr_mod"
  ];
  boot.kernelModules = [ "kvm-amd" ];

  # Ryzen 5 5600G (Zen 3) + AMD iGPU
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
  hardware.enableRedistributableFirmware = true;

  # The media SSD. Mounted by UUID so a reinstall never touches it.
  # nofail: a dead data disk must not stop the box from booting.
  fileSystems."/srv" = {
    device = "/dev/disk/by-uuid/da5090a0-8519-45e7-822f-c1f41e77c90c";
    fsType = "ext4";
    options = [ "nofail" "x-systemd.device-timeout=10s" ];
  };

  # ZRAM swap is configured in default.nix; no disk swap device.
  swapDevices = [ ];

  boot.kernel.sysctl."vm.swappiness" = 10;
}
