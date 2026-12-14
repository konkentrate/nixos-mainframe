# btrfs snapshots of the OS, not of data (/srv is ext4 and not snapshotted).
#
# These protect against a bad rebuild touching state (databases, /var/lib) and
# let you roll back a whole subvolume — they are NOT backups: same disk, same
# machine. NixOS generations already cover config rollback; this covers state.
{ pkgs, ... }:

{
  services.snapper = {
    snapshotRootOnBoot = true; # a "this is what booted" snapshot every boot

    configs.root = {
      SUBVOLUME = "/"; # the @ subvolume, snapshot dir is /.snapshots
      ALLOW_USERS = [ "top" ]; # so you can run `snapper` without sudo
      TIMELINE_CREATE = true;
      TIMELINE_CLEANUP = true;
      TIMELINE_LIMIT_HOURLY = 6;
      TIMELINE_LIMIT_DAILY = 7;
      TIMELINE_LIMIT_WEEKLY = 4;
      TIMELINE_LIMIT_MONTHLY = 0;
      TIMELINE_LIMIT_YEARLY = 0;
    };
  };

  # monthly scrub catches bitrot early; btrfs snapshots do not verify data
  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
    fileSystems = [ "/" ];
  };
}
