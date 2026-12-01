# An offline evaluator for the tailnet policy's `tests` (#352), so the tests run in every
# CI run without a Tailscale credential. Tailscale's own evaluation (the GitOps action's
# `test`, or the console) remains the authority; this one covers the subset of the policy
# language tailscale/policy.nix generates, and `unknownForms` names anything outside it, so
# a rule it cannot judge fails the suite instead of passing unjudged.
#
# Subset: `accept` rules whose src entries are `hosts` aliases or tags, and whose dst
# entries are `<alias>:<ports>` with ports "*", "N", "N-M" or a comma list of those.
# No `proto`, so a rule covers TCP, UDP and ICMP alike, as in Tailscale.
let
  inherit (builtins) all any concatMap elemAt filter hasAttr head isString length match split toJSON;
  splitOn = sep: s: filter isString (split sep s);
  toInt = s: builtins.fromJSON s;

  parseDst = s: let
    m = match "(.+):([0-9*,-]+)" s;
  in
    if m == null
    then null
    else {
      host = elemAt m 0;
      ports = elemAt m 1;
    };

  portIn = spec: port:
    spec
    == "*"
    || any (part: let
      r = splitOn "-" part;
    in
      if length r == 1
      then toInt (head r) == port
      else toInt (elemAt r 0) <= port && port <= toInt (elemAt r 1))
    (splitOn "," spec);

  isTag = s: match "tag:[a-z0-9-]+" s != null;
in rec {
  inherit parseDst portIn;

  # Does `policy` let `src` (a hosts alias or a tag) reach `dst` ("<alias>:<port>")?
  accepts = policy: src: dst: let
    d = parseDst dst;
    port = toInt d.ports;
  in
    any (rule:
      rule.action
      == "accept"
      && builtins.elem src rule.src
      && any (e: let
        p = parseDst e;
      in
        p.host == d.host && portIn p.ports port)
      rule.dst)
    policy.acls;

  # Every test entry that does not hold, as a readable line. [] means all pass.
  failures = policy:
    concatMap (t:
      map (d: "${t.src} should reach ${d}") (filter (d: !(accepts policy t.src d)) (t.accept or []))
      ++ map (d: "${t.src} must not reach ${d}") (filter (accepts policy t.src) (t.deny or [])))
    policy.tests;

  # Anything in the policy this evaluator does not understand. [] means it judged it all.
  unknownForms = policy: let
    alias = s: hasAttr s policy.hosts;
    badRule = r:
      r.action
      != "accept"
      || r ? proto
      || !(all (s: alias s || isTag s) r.src)
      || !(all (e: let p = parseDst e; in p != null && alias p.host) r.dst);
    badTest = t:
      !(alias t.src || isTag t.src)
      || !(all (e: let p = parseDst e; in p != null && alias p.host && match "[0-9]+" p.ports != null) ((t.accept or []) ++ (t.deny or [])));
  in
    map toJSON (filter badRule policy.acls ++ filter badTest policy.tests);
}
