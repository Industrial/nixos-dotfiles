# Suite for the tailnet policy (#352): tailscale/policy.nix and its rendering.
#
# The policy is generated from common/fleet.nix, its HuJSON must be that rendering (so
# neither can drift), its own `tests` must hold under the offline evaluator, the deny
# cases the ticket names must be there, and every port must be the one the module that
# opens it uses.
let
  assay = import ../common/assay/default.nix;
  nixos = import ../common/assay/nixos.nix;
  inherit (nixos) lib;
  fleet = import ../common/fleet.nix;
  ev = import ./evaluate.nix;
  policy = import ./policy.nix {};

  # HuJSON as tailscale/render.sh writes it: whole-line // comments, then plain JSON.
  stripComments = text: lib.concatStringsSep "\n" (lib.filter (l: builtins.match "[[:space:]]*//.*" l == null) (lib.splitString "\n" text));
  committed = builtins.fromJSON (stripComments (builtins.readFile ./policy.hujson));

  members = lib.filter (n: !(lib.hasSuffix "-v6" n)) (lib.attrNames policy.hosts);
  allDst = lib.concatMap (r: r.dst) policy.acls;
  dstPorts = host: lib.concatMap (e: let p = ev.parseDst e; in lib.optional (p.host == host) p.ports) allDst;

  tablet = lib.findFirst (t: t.src == "tag:tablet") {} policy.tests;
  agent = lib.findFirst (t: t.src == "tag:agent") {} policy.tests;
  sweep = ["22" "80" "111" "443" "2049" "3000" "4001" "4243" "5100" "7818" "8083" "8990" "9001" "9002" "21116" "31337"];

  module = m: nixos.eval {modules = [m];};
  nfs = module ../features/storage/nfs-server/default.nix;
  comin = module ../features/fleet/comin.nix;
  vpilotOnMuninn = nixos.eval {modules = [../features/ai/vpilot/default.nix {networking.hostName = "muninn";}];};
  exporter = nixos.eval {
    modules = [../features/monitoring/prometheus-exporter/default.nix];
    settings.hostname = "mimir";
  };
in
  assay.suite "tailnet-policy" {
    # policy.hujson is exactly `bash tailscale/render.sh`.
    hujsonIsTheRendering = assay.eq committed policy;

    # Every fleet host with tailnet addresses is in the policy, IPv4 and IPv6.
    everyHostHasBothAliases = assay.eq (lib.attrNames policy.hosts) (lib.sort lib.lessThan (lib.concatMap (n: [n "${n}-v6"]) fleet.names));
    addressesAreTailnet = assay.eq (lib.filter (n: let a = policy.hosts.${n}; in builtins.match "100\\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\\.[0-9]+\\.[0-9]+" a == null && builtins.match "fd7a:115c:a1e0:[0-9a-f:]+" a == null) (lib.attrNames policy.hosts)) [];
    # Every address is the inventory's, never typed in the policy.
    addressesFromTheInventory = assay.eq (lib.filter (n: policy.hosts.${n} != fleet.hosts.${n}.tailscaleIp || policy.hosts."${n}-v6" != fleet.hosts.${n}.tailscaleIp6) members) [];

    # A rule that names a host by IPv4 also names its IPv6 twin, so MagicDNS's AAAA answer
    # is not dropped.
    rulesCoverBothFamilies = let
      v4 = lib.filter (s: !(lib.hasSuffix "-v6" s));
      twin = e: let p = ev.parseDst e; in "${p.host}-v6:${p.ports}";
    in
      assay.eq (lib.filter (r:
        lib.any (s: !(lib.elem "${s}-v6" r.src)) (v4 r.src)
        || lib.any (e: !(lib.elem (twin e) r.dst)) (lib.filter (e: !(lib.hasSuffix "-v6" (ev.parseDst e).host)) r.dst)
        || lib.length r.dst != 2 * lib.length (lib.filter (e: !(lib.hasSuffix "-v6" (ev.parseDst e).host)) r.dst))
      policy.acls) [];

    # The evaluator understands every rule and test, and every test holds.
    evaluatorKnowsEveryForm = assay.eq (ev.unknownForms policy) [];
    policyTestsPass = assay.eq (ev.failures policy) [];

    # AC 2: a tablet reaches no ssh or admin port on mimir.
    tabletDeniedMimirAdmin = assay.eq (lib.all (p: lib.elem "mimir:${p}" (tablet.deny or [])) ["22" "3000" "8083" "9001"]) true;
    # AC 2: an agent microVM reaches nothing: the test lists every member, and no rule
    # names any tag as a source.
    agentTestCoversEveryMember = assay.eq (lib.all (n: lib.any (d: lib.hasPrefix "${n}:" d) (agent.deny or [])) members) true;
    noRuleForAnyTag = assay.eq (lib.filter (s: lib.hasPrefix "tag:" s) (lib.concatMap (r: r.src) policy.acls)) [];
    agentReachesNothingOnASweep = assay.eq (lib.filter (d: ev.accepts policy "tag:agent" d) (lib.concatMap (n: map (p: "${n}:${p}") sweep) (lib.attrNames policy.hosts))) [];
    tagsAreDefined = assay.eq (lib.attrNames policy.tagOwners) ["tag:agent" "tag:desktop" "tag:laptop" "tag:server" "tag:tablet"];

    # The ssh safety net: drakkar, mimir and muninn reach each other's sshd both ways.
    sshBetweenOperators = assay.eq (lib.filter (pair: !(ev.accepts policy (builtins.elemAt pair 0) "${builtins.elemAt pair 1}:22")) (lib.concatMap (a: map (b: [a b]) ["drakkar" "mimir" "muninn" "drakkar-v6" "mimir-v6" "muninn-v6"]) ["drakkar" "mimir" "muninn"])) [];

    # Ports are the ones the modules open.
    nfsPortsMatchTheServer = assay.eq (dstPorts "mimir" != [] && lib.elem (lib.concatMapStringsSep "," toString nfs.networking.firewall.interfaces.tailscale0.allowedTCPPorts) (dstPorts "mimir")) true;
    scrapePortsMatchTheExporters = assay.eq (lib.elem "${toString comin.services.comin.exporter.port},${toString exporter.services.prometheus.exporters.node.port}" (dstPorts "drakkar")) true;
    vcachePortIsTheFleetPort = assay.eq (lib.elem (toString fleet.cachePort) (dstPorts "drakkar")) true;
    # vpilot's mesh: drakkar reaches muninn's vpilot (vatlas' fleet), over both families, on
    # the port features/ai/vpilot listens on; a host off the mesh (huginn) is not a target.
    meshDrakkarToMuninn = assay.eq (map (d: ev.accepts policy "drakkar" d) ["muninn:${toString fleet.meshPort}" "muninn-v6:${toString fleet.meshPort}"]) [true true];
    # mimir is on the mesh too: drakkar and muninn reach it, and it reaches them, both families.
    meshToAndFromMimir = let
      p = toString fleet.meshPort;
    in
      assay.eq (map (pair: ev.accepts policy (builtins.elemAt pair 0) (builtins.elemAt pair 1)) [
        ["drakkar" "mimir:${p}"]
        ["drakkar" "mimir-v6:${p}"]
        ["muninn" "mimir:${p}"]
        ["mimir" "drakkar:${p}"]
        ["mimir" "muninn-v6:${p}"]
      ]) [true true true true true];
    meshPortIsTheVpilotPort = assay.eq (lib.hasSuffix ":${toString fleet.meshPort}" vpilotOnMuninn.services.id_vpilot.mesh.listen) true;
    meshNotToOffMeshHosts = assay.eq (ev.accepts policy "drakkar" "huginn:${toString fleet.meshPort}") false;

    # The rollback is the allow-all policy (see its header), so restoring it cannot lock out.
    rollbackAllowsEverything = assay.eq (lib.hasInfix ''{"action": "accept", "src": ["*"], "dst": ["*:*"]}'' (builtins.readFile ./rollback.hujson)) true;
  }
