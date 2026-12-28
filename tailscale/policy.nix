# The tailnet policy (#352), generated from common/fleet.nix.
#
# tailscale/policy.hujson is this file rendered (`bash tailscale/render.sh`), and
# tailscale/policy.assay.nix fails when the two differ, so the HuJSON cannot drift from
# the inventory. The HuJSON is what Tailscale reads (GitOps, or a paste into the console).
#
# Model: rules name hosts by tailnet address (the `hosts` aliases), not by tag. No node is
# tagged today (all four are owned by Industrial@github, measured 2026-12-01), and a rule by
# tag would match nothing until Tom tags them: that is a lockout. Addresses survive tagging,
# so the same rules keep working after it. `tagOwners` defines the role tags so they can be
# assigned and tested; `tag:agent` (#353) gets no rule at all.
#
# Every rule is a flow the tree declares or one measured with `ss -tn` as tom on drakkar,
# mimir and muninn (2026-12-01, tailscale/flows.nix). Nothing measured is left out. The
# rules carry no `proto`, so each allows TCP, UDP and ICMP on its ports.
#
# Each host gets two aliases: `<name>` (IPv4) and `<name>-v6` (its fd7a: address). MagicDNS
# answers with both, so a rule for the IPv4 alias alone would drop a client that picks
# IPv6. Rules always list both; the suite checks it.
{fleet ? import ../common/fleet.nix}: let
  inherit (builtins) attrNames concatMap elem filter listToAttrs map toString;

  ip4 = name: fleet.hosts.${name}.tailscaleIp or null;
  ip6 = name: fleet.hosts.${name}.tailscaleIp6 or null;

  # Tailnet members: inventory hosts with both addresses, in fleet order.
  members = filter (n: ip4 n != null && ip6 n != null) fleet.order;
  role = r: filter (fleet.hasRole r) members;
  only = names: filter (n: elem n names) members;

  # Tablets are kept out of the operator set: no ssh into mimir, no dashboards (AC 2).
  tablets = role "tablet";
  operators = filter (n: !(elem n tablets)) members;

  caches = filter (fleet.isCacheIn fleet.hosts) members;
  pushers = only fleet.cachePushers;
  builders = only (map (b: b.name) fleet.builders);
  monitoring = role "monitoring";
  nfsServers = role "nfs-server";
  nfsClients = only fleet.nfsClients;
  relays = role "remote-desktop-relay";
  alerting = only (filter (n: n != null) [fleet.alertingHost]);
  mesh = only fleet.meshHosts;

  # Ports. Each is checked against the module that opens it in tailscale/policy.assay.nix.
  ports = {
    ssh = "22";
    vcache = toString fleet.cachePort; # features/nix/vcache
    nfs = "111,2049,20048"; # features/storage/nfs-server
    scrape = "4243,9002"; # comin exporter, node_exporter
    dashboards = "3000,4001,8083,9001"; # grafana, searx (homepage links it), homepage, prometheus
    relay = "21115-21119"; # RustDesk hbbs/hbbr; 21116 is TCP and UDP
    tearsheets = "8990"; # measured only: see `measured` below
    alertmanager = toString fleet.alertmanagerPort; # features/monitoring/alerting
    ntfy = toString fleet.ntfyPort; # features/monitoring/alerting
    mesh = toString fleet.meshPort; # features/ai/vpilot (QUIC, UDP)
  };

  aliases = name: [name "${name}-v6"];
  dst = names: port: concatMap (n: map (a: "${a}:${port}") (aliases n)) names;
  src = concatMap aliases;

  # What the tree does not declare but the hosts were seen doing.
  measured = [
    {
      why = "nautilus-trader tearsheet server (`trader serve --bind <mimir> --port 8990`, a user process, not in the tree), browsed from drakkar and muninn";
      from = operators;
      to = role "server";
      port = ports.tearsheets;
    }
  ];

  grants =
    [
      {
        why = "ssh from operator hosts to every host: operator logins, vdeploy wake (`fleet deploy`), remote builds";
        from = operators;
        to = members;
        port = ports.ssh;
      }
      {
        why = "vpush: cache pushers to the cache over ssh (nix-daemon --stdio)";
        from = pushers;
        to = caches;
        port = ports.ssh;
      }
      {
        why = "remote builds: every host may build on a builder over ssh";
        from = members;
        to = builders;
        port = ports.ssh;
      }
      {
        why = "vcache: every host substitutes from the cache (also vdeploy's eval cache)";
        from = members;
        to = caches;
        port = ports.vcache;
      }
      {
        why = "NFS: nfs-client hosts mount the server's /data";
        from = nfsClients;
        to = nfsServers;
        port = ports.nfs;
      }
      {
        why = "Prometheus: monitoring hosts scrape node_exporter and comin on every host";
        from = monitoring;
        to = members;
        port = ports.scrape;
      }
      {
        why = "dashboards on monitoring hosts, from operator hosts";
        from = operators;
        to = monitoring;
        port = ports.dashboards;
      }
      {
        why = "alerts: monitoring hosts' Prometheus send to the alerting host's Alertmanager (#672)";
        from = monitoring;
        to = alerting;
        port = ports.alertmanager;
      }
      {
        why = "alerts: operator hosts read and subscribe to the alerting host's ntfy (#672)";
        from = operators;
        to = alerting;
        port = ports.ntfy;
      }
      {
        why = "vpilot's mesh: operator hosts on the mesh reach every mesh host's vpilot (vatlas, `vpilot --remote`); mutual TLS with pinned certificates behind it";
        from = filter (n: elem n mesh) operators;
        to = mesh;
        port = ports.mesh;
      }
      {
        why = "RustDesk: every host registers with and relays through the relay host";
        from = members;
        to = relays;
        port = ports.relay;
      }
    ]
    ++ measured;

  nonEmpty = filter (g: g.from != [] && g.to != []) grants;

  # Expand "a,b" and "lo-hi" into single test ports (a range is tested at both ends).
  splitOn = sep: s: filter builtins.isString (builtins.split sep s);
  testPorts = p: concatMap (splitOn "-") (splitOn "," p);
  grantedTo = s:
    concatMap (g:
      if elem s g.from
      then concatMap (a: map (p: "${a}:${p}") (testPorts g.port)) (concatMap aliases g.to)
      else [])
    nonEmpty;
  uniq = xs:
    attrNames (listToAttrs (map (x: {
        name = x;
        value = null;
      })
      xs));

  # A port no grant mentions: proves "everything else is denied" between members.
  unusedPort = "31337";

  adminPorts = ["22" "3000" "4001" "8083" "9001" ports.tearsheets];
  everyPort = uniq (concatMap (g: testPorts g.port) nonEmpty);
in {
  tagOwners = listToAttrs (map (t: {
    name = "tag:${t}";
    value = ["autogroup:admin"];
  }) ["agent" "desktop" "laptop" "server" "tablet"]);

  hosts = listToAttrs (concatMap (n: [
      {
        name = n;
        value = ip4 n;
      }
      {
        name = "${n}-v6";
        value = ip6 n;
      }
    ])
    members);

  acls =
    map (g: {
      action = "accept";
      src = src g.from;
      dst = dst g.to g.port;
    })
    nonEmpty;

  tests =
    # Every member reaches exactly what it is granted, and not an unused port on any member.
    map (s: {
      src = s;
      accept = uniq (grantedTo s);
      deny = map (n: "${n}:${unusedPort}") (filter (n: n != s) members);
    })
    members
    # Tablets: no ssh or admin ports on the servers and monitoring hosts (AC 2).
    ++ map (s: {
      src = s;
      deny = concatMap (n: map (p: "${n}:${p}") adminPorts) (uniq (role "server" ++ monitoring));
    })
    tablets
    ++ [
      {
        src = "tag:tablet";
        deny = concatMap (n: map (p: "${n}:${p}") adminPorts) (uniq (role "server" ++ monitoring));
      }
      # An agent microVM (#353) reaches nothing in the fleet, on any port a rule opens.
      {
        src = "tag:agent";
        deny = concatMap (n: map (p: "${n}:${p}") everyPort) members;
      }
    ];
}
