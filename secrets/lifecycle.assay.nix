# Assay: every secret has a declared lifecycle (#368, ADR-0015). The CI check that refuses
# an undeclared secret: a key in a sops file with no entry in the lifecycle file next to it
# fails here, as does an entry whose key is gone, or one with a missing purpose, a date that
# is not YYYY-MM-DD, a rotation before the creation, or neither an interval nor an expiry.
# Key names and sops metadata only: nothing is decrypted.
let
  assay = import ../common/assay/default.nix;
  lifecycle = import ./lifecycle.nix;

  isDate = s: builtins.isString s && builtins.match "[0-9]{4}-[0-9]{2}-[0-9]{2}" s != null;
  isDuration = s: builtins.isString s && builtins.match "[0-9]+[smhdw]?" s != null;

  # What is wrong with one entry, as text; [] when nothing is.
  entryProblems = key: e: let
    has = n: e ? ${n} && e.${n} != null;
  in
    builtins.filter (p: p != null) [
      (
        if has "purpose" && e.purpose != ""
        then null
        else "${key}: no purpose"
      )
      (
        if has "created" && isDate e.created
        then null
        else "${key}: created is not YYYY-MM-DD"
      )
      (
        if has "rotated" && isDate e.rotated
        then null
        else "${key}: rotated is not YYYY-MM-DD"
      )
      (
        if has "created" && has "rotated" && isDate e.created && isDate e.rotated && builtins.lessThan e.rotated e.created
        then "${key}: rotated before it was created"
        else null
      )
      (
        if (has "rotateEvery" && isDuration e.rotateEvery) || (has "expires" && isDate e.expires)
        then null
        else "${key}: neither a rotateEvery duration nor an expires date"
      )
      (
        if has "readers" && builtins.isList e.readers
        then null
        else "${key}: no readers list"
      )
    ];

  # Everything wrong with one sops file's keys against its declarations.
  problems = name: keys: declared:
    map (k: "${name}: ${k} is undeclared") (builtins.filter (k: !(declared ? ${k})) keys)
    ++ map (k: "${name}: ${k} is declared but not in the file") (builtins.filter (k: !(builtins.elem k keys)) (builtins.attrNames declared))
    ++ builtins.concatLists (map (k: map (p: "${name}: ${p}") (entryProblems k declared.${k})) (builtins.attrNames declared));

  fileProblems = f: problems f.name (lifecycle.keysOf f) (lifecycle.declaredOf f);

  good = {
    purpose = "fixture";
    created = "2026-12-01";
    rotated = "2026-12-01";
    rotateEvery = "365d";
    readers = [];
  };
in
  assay.suite "secrets-lifecycle" {
    # The real files: every sops file has its lifecycle file, and nothing is wrong in any.
    everyFileHasALifecycleFile = assay.eq (map (f: f.name) (builtins.filter (f: !(builtins.pathExists f.lifecycle)) lifecycle.all)) [];
    everySecretIsDeclared = assay.eq (builtins.concatMap fileProblems lifecycle.all) [];
    theFilesAreFound = assay.eq (map (f: f.name) lifecycle.all) ["secrets/hosts/drakkar.json" "secrets/hosts/mimir.json" "secrets/hosts/muninn.json" "secrets/shared.json"];
    aHostDecryptsItsOwnAndTheShared = assay.eq (map (f: f.name) (lifecycle.forHost "mimir")) ["secrets/hosts/mimir.json" "secrets/shared.json"];

    # The check itself refuses what it should (fixtures).
    refusesAnUndeclaredSecret = assay.eq (problems "f" ["a" "new"] {a = good;}) ["f: new is undeclared"];
    refusesAStaleDeclaration = assay.eq (problems "f" [] {a = good;}) ["f: a is declared but not in the file"];
    refusesABadDate = assay.eq (problems "f" ["a"] {a = good // {rotated = "1 Dec";};}) ["f: a: rotated is not YYYY-MM-DD"];
    refusesNoDueDate = assay.eq (problems "f" ["a"] {a = builtins.removeAttrs good ["rotateEvery"];}) ["f: a: neither a rotateEvery duration nor an expires date"];
    acceptsAnExpiryAlone = assay.eq (problems "f" ["a"] {a = (builtins.removeAttrs good ["rotateEvery"]) // {expires = "2027-01-01";};}) [];
    refusesARotationBeforeCreation = assay.eq (problems "f" ["a"] {a = good // {rotated = "2026-11-01";};}) ["f: a: rotated before it was created"];
  }
