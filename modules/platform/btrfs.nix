# Data integrity only — no snapshots.
#
# NixOS generations already roll back configuration; the mutable state we keep
# (service DBs, certs) is disposable, and /srv (media, models) lives on another
# disk that is never snapshotted anyway. So snapshots would be redundant here.
# What remains is a monthly scrub, which catches bitrot early and is free.
{ ... }:

{
  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
    fileSystems = [ "/" ];
  };
}
