# Additional filesystems not managed by disko.
#
# None. mimir's /data at /mnt/mimir comes from features.storage.nfs-client, enabled in
# configuration.nix, as on the other nfs-client hosts; do not declare it here as well.
_: {
  fileSystems = {};
}
