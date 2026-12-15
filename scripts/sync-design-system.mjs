#!/usr/bin/env node
// Copies the built Olli Social design-system packages into vendor/olli-social-design.
//
// The design system (olli-social-design) is not published to a registry, and Vercel
// builds this app from GitHub, so the app carries a copy of the built packages and
// installs them as file: dependencies. Run this after rebuilding the design system:
//
//   (cd ../olli-social-design && pnpm build:packages)
//   node scripts/sync-design-system.mjs [path-to-olli-social-design]
//
// Only what the app uses is copied: tokens (dist), fonts (woff2, CSS, licences) and
// icons (React components, index, licences). The icon SVG files are left out.
import { cpSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from 'node:fs'
import { dirname, join, resolve } from 'node:path'
import { fileURLToPath } from 'node:url'

const appRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..')
const source = resolve(process.argv[2] ?? process.env.OLLI_DESIGN_DIR ?? join(appRoot, '..', 'olli-social-design'))
const target = join(appRoot, 'vendor', 'olli-social-design')

const packages = {
  tokens: ['package.json', 'dist'],
  fonts: ['package.json', 'inter.css', 'jetbrains-mono.css', 'index.json', 'files', 'licenses'],
  icons: ['package.json', 'dist/react', 'dist/index.json', 'licenses'],
}

if (!existsSync(join(source, 'packages', 'tokens', 'dist', 'tokens.css'))) {
  console.error(`No built design system at ${source}. Run pnpm build:packages there first.`)
  process.exit(1)
}

rmSync(target, { recursive: true, force: true })
for (const [name, entries] of Object.entries(packages)) {
  for (const entry of entries) {
    const from = join(source, 'packages', name, entry)
    const to = join(target, name, entry)
    mkdirSync(dirname(to), { recursive: true })
    cpSync(from, to, { recursive: true, filter: (path) => !path.includes('node_modules') })
  }
  // The vendored copies have no build step and no dev dependencies.
  const manifestPath = join(target, name, 'package.json')
  const manifest = JSON.parse(readFileSync(manifestPath, 'utf8'))
  delete manifest.scripts
  delete manifest.devDependencies
  writeFileSync(manifestPath, JSON.stringify(manifest, null, 2) + '\n')
}

writeFileSync(
  join(target, 'VENDORED.md'),
  [
    '# Vendored design system',
    '',
    `Copied from \`olli-social-design\` by \`scripts/sync-design-system.mjs\` on ${new Date().toISOString().slice(0, 10)}.`,
    'Do not edit these files: change the design system and run the script again.',
    '',
    `Packages: ${Object.keys(packages).map((name) => `@olli-social/${name}`).join(', ')}.`,
    '',
  ].join('\n'),
)
console.log(`Synced ${Object.keys(packages).join(', ')} from ${source} to ${target}`)
