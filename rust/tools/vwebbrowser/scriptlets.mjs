// uBlock Origin's scriptlets as resources for Brave's adblock engine
// (src/blocker.vlt), at build time (default.nix): `node scriptlets.mjs
// UBLOCK_SRC OUT.json`. The same conversion as Brave's packager
// (brave-core-crx-packager, lib/adBlockRustUtils.js): each builtin
// scriptlet's function source, base64, with its aliases and dependencies.
// A scriptlet uBO only lets trusted lists use (`requiresTrust`) gets
// permission bit 0, which the browser grants no list, so EasyList cannot
// call it.
import { writeFileSync } from 'node:fs'
import { join } from 'node:path'
import { pathToFileURL } from 'node:url'

const [source, out] = process.argv.slice(2)
const url = pathToFileURL(join(source, 'src/js/resources/scriptlets.js'))
const { builtinScriptlets } = await import(url.href)

const names = new Set(builtinScriptlets.map((s) => s.name))
const resources = builtinScriptlets.map((s) => {
  for (const dep of s.dependencies ?? []) {
    if (!names.has(dep)) {
      throw new Error(`scriptlet ${s.name} needs ${dep}, which is missing`)
    }
  }
  return {
    name: s.name,
    aliases: s.aliases ?? [],
    kind: { mime: 'application/javascript' },
    content: Buffer.from(s.fn.toString()).toString('base64'),
    dependencies: s.dependencies ?? [],
    ...(s.requiresTrust ? { permission: 1 } : {}),
  }
})
resources.sort((a, b) => (a.name < b.name ? -1 : a.name > b.name ? 1 : 0))
writeFileSync(out, JSON.stringify(resources))
console.log(`${resources.length} scriptlets`)
