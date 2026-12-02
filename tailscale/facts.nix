# The fleet facts vtailnet's lockout check needs (#657), from common/fleet.nix: the same
# facts tailscale/lockout-check.sh evaluated with nix-instantiate. features/fleet/vtailnet
# renders them into the store for the installed wrapper; from a checkout:
#   nix-instantiate --eval --strict --json tailscale/facts.nix > .tmp/tailnet/facts.json
let
  fleet = import ../common/fleet.nix;
  first = role: builtins.head (fleet.withRole role);
in {
  # The cache vpush and vcache are probed against: the first binary cache.
  cache = (builtins.head fleet.binaryCaches).name;
  # Monitoring hosts scrape node_exporter on every member and serve the dashboards.
  monitoring = fleet.withRole "monitoring";
  # Tablets reach only the cache.
  tablets = fleet.withRole "tablet";
  # NFS clients stat their mount of the server.
  inherit (fleet) nfsClients;
  relay = first "remote-desktop-relay";
  server = first "server";
  # Who logs in to the source hosts and over ssh: the operator (the feature passes its
  # settings.username).
  user = "tom";
}
