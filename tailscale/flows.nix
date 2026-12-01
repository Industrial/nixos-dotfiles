# Tailnet flows measured on the fleet (#352): what the policy must keep allowing.
#
# Measured as tom, no root, on 2026-12-01: `ss -tn state established` on drakkar, mimir and
# muninn, sampled every 15 s for 30 min, filtered to tailnet addresses, and reduced to
# client -> server:port (the server side is the listening socket). huginn was offline
# (last seen 59 days earlier), so nothing of its own is measured; its rules come from the
# tree only.
#
# tailscale/policy.assay.nix checks that the policy accepts every flow here, over IPv4
# and IPv6. A flow seen later is added here first, then to the policy.
[
  {
    from = "drakkar";
    to = "mimir";
    port = 22;
    what = "operator ssh";
  }
  {
    from = "drakkar";
    to = "muninn";
    port = 22;
    what = "operator ssh";
  }
  {
    from = "muninn";
    to = "drakkar";
    port = 22;
    what = "vpush to the cache (ssh nix-daemon --stdio), operator ssh";
  }
  {
    from = "muninn";
    to = "drakkar";
    port = 5100;
    what = "vcache substitution";
  }
  {
    from = "mimir";
    to = "drakkar";
    port = 5100;
    what = "vcache substitution";
  }
  {
    from = "drakkar";
    to = "mimir";
    port = 2049;
    what = "NFSv4.2 mount of mimir:/data on /mnt/mimir";
  }
  {
    from = "mimir";
    to = "drakkar";
    port = 9002;
    what = "prometheus scrapes node_exporter";
  }
  {
    from = "mimir";
    to = "muninn";
    port = 9002;
    what = "prometheus scrapes node_exporter";
  }
  {
    from = "muninn";
    to = "drakkar";
    port = 9002;
    what = "prometheus (monitoring standby) scrapes node_exporter";
  }
  {
    from = "muninn";
    to = "mimir";
    port = 9002;
    what = "prometheus (monitoring standby) scrapes node_exporter";
  }
  {
    from = "drakkar";
    to = "mimir";
    port = 8990;
    what = "nautilus-trader tearsheet server, a user process bound to mimir's tailnet address";
  }
  {
    from = "muninn";
    to = "mimir";
    port = 8990;
    what = "nautilus-trader tearsheet server";
  }
]
