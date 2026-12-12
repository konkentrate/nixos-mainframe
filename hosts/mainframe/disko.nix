# DISKO DESTROYS THE TARGET DISK.
# Only used when installing: nixos-install --flake .#mainframe (with disko in the ISO),
# or `disko` explicitly. A normal `nixos-rebuild switch` never repartitions.
{
  disko.devices.disk.os = {
    type = "disk";
    device = "/dev/disk/by-id/ata-Samsung_SSD_860_EVO_1TB_S3Z9NB0M351883J";

    content = {
      type = "gpt";
      partitions = {
        ESP = {
          size = "1G";
          type = "EF00";
          content = {
            type = "filesystem";
            format = "vfat";
            mountpoint = "/boot";
            mountOptions = [ "umask=0077" ];
          };
        };

        root = {
          size = "100%";
          content = {
            type = "btrfs";
            extraArgs = [ "-f" ];
            subvolumes = {
              "/" = {
                mountpoint = "/";
                mountOptions = [ "compress=zstd" "noatime" ];
              };
              "/home" = {
                mountpoint = "/home";
                mountOptions = [ "compress=zstd" "noatime" ];
              };
              "/nix" = {
                mountpoint = "/nix";
                mountOptions = [ "compress=zstd" "noatime" ];
              };
              "/var/log" = {
                mountpoint = "/var/log";
                mountOptions = [ "compress=zstd" ];
              };
              # snapshots of the OS, not of Bulk data (/srv is a separate disk)
              "/.snapshots" = {
                mountpoint = "/.snapshots";
                mountOptions = [ "compress=zstd" "noatime" ];
              };
            };
          };
        };
      };
    };
  };
}
