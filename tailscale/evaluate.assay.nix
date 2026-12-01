# Suite for tailscale/evaluate.nix, the offline policy-test evaluator (#352), on a small
# hand-written policy whose answers are known.
let
  assay = import ../common/assay/default.nix;
  ev = import ./evaluate.nix;
  policy = {
    hosts = {
      a = "100.64.0.1";
      b = "100.64.0.2";
    };
    acls = [
      {
        action = "accept";
        src = ["a"];
        dst = ["b:22" "b:111,2049" "b:21115-21119"];
      }
      {
        action = "accept";
        src = ["tag:x"];
        dst = ["a:*"];
      }
    ];
    tests = [
      {
        src = "a";
        accept = ["b:22" "b:2049" "b:21117"];
        deny = ["b:23" "b:21120" "a:22"];
      }
      {
        src = "b";
        deny = ["a:22"];
      }
    ];
  };
  broken =
    policy
    // {
      tests = [
        {
          src = "b";
          accept = ["a:22"];
          deny = [];
        }
      ];
    };
in
  assay.suite "tailnet-policy-evaluator" {
    parsesDst = assay.eq (ev.parseDst "b:21115-21119") {
      host = "b";
      ports = "21115-21119";
    };
    singlePort = assay.eq (map (ev.portIn "22") [22 23]) [true false];
    portList = assay.eq (map (ev.portIn "111,2049") [111 2049 2048]) [true true false];
    portRange = assay.eq (map (ev.portIn "21115-21119") [21114 21115 21119 21120]) [false true true false];
    anyPort = assay.eq (ev.portIn "*" 31337) true;

    sourceMatters = assay.eq (map (s: ev.accepts policy s "b:22") ["a" "b" "tag:x"]) [true false false];
    tagRule = assay.eq (ev.accepts policy "tag:x" "a:9") true;

    passingTests = assay.eq (ev.failures policy) [];
    failingTestIsNamed = assay.eq (ev.failures broken) ["b should reach a:22"];

    # A `*` source is outside the subset, so it is reported rather than misjudged.
    knowsItsSubset = assay.eq (ev.unknownForms policy) [];
    reportsWildcardSource = assay.eq (builtins.length (ev.unknownForms (policy
      // {
        acls = [
          {
            action = "accept";
            src = ["*"];
            dst = ["*:*"];
          }
        ];
      })))
    1;
    reportsUnknownHost = assay.eq (builtins.length (ev.unknownForms (policy
      // {
        acls = [
          {
            action = "accept";
            src = ["a"];
            dst = ["c:22"];
          }
        ];
      })))
    1;
  }
