# Colocated suite for tailscale/facts.nix (#657): the facts vtailnet's lockout check reads
# are common/fleet.nix's, with the shapes vtailnet parses (names, lists of names).
let
  assay = import ../common/assay/default.nix;
  fleet = import ../common/fleet.nix;
  facts = import ./facts.nix;
  isName = n: builtins.isString n && builtins.hasAttr n fleet.hosts;
in
  assay.suite "facts" {
    exactlyTheFieldsVtailnetReads = assay.eq (builtins.attrNames facts) ["cache" "monitoring" "nfsClients" "relay" "server" "tablets" "user"];
    cacheIsTheFirstBinaryCache = assay.eq facts.cache (builtins.head fleet.binaryCaches).name;
    rolesFromTheFleet = assay.eq [facts.monitoring facts.tablets facts.nfsClients] [(fleet.withRole "monitoring") (fleet.withRole "tablet") fleet.nfsClients];
    everyNameIsAFleetHost =
      assay.eq (builtins.all isName ([facts.cache facts.relay facts.server] ++ facts.monitoring ++ facts.tablets ++ facts.nfsClients)) true;
    theOperator = assay.eq facts.user "tom";
  }
