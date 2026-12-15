// Run with: npm test
// Queries that share a cache key share what is cached under it. If two fill it
// differently, whichever page loads first breaks the other: the campaign form
// once cached a bare product list where Settings > Products caches
// { products, meta }, and "t.map is not a function" followed. Pick a part of
// the response out with `select`, which leaves the cache alone.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync, readdirSync, statSync } from 'node:fs'
import { join, relative } from 'node:path'

const root = new URL('.', import.meta.url).pathname

function sourceFiles(dir, found = []) {
  for (const name of readdirSync(dir)) {
    const path = join(dir, name)
    if (statSync(path).isDirectory()) sourceFiles(path, found)
    else if (/\.tsx?$/.test(name)) found.push(path)
  }
  return found
}

// queryKey: [...], queryFn: () => ... up to the next option or the line's end.
const QUERY = /queryKey:\s*(\[[^\]]*\])\s*,\s*queryFn:\s*(\([^)]*\)\s*=>\s*[^\n]*?)\s*(?:,\s*\n|,\s*(?:enabled|select|staleTime|refetch\w*|retry|gcTime|placeholderData|initialData)\b|\s*\}\)?\s*\n|\n)/g

test('queries that share a cache key fetch it the same way', () => {
  const fetches = new Map()
  for (const file of sourceFiles(root)) {
    for (const [, key, fn] of readFileSync(file, 'utf8').matchAll(QUERY)) {
      const normal = { key: key.replace(/\s+/g, ' '), fn: fn.replace(/\s+/g, ' ').replace(/,$/, '').trim() }
      const seen = fetches.get(normal.key) ?? new Map()
      seen.set(normal.fn, [...(seen.get(normal.fn) ?? []), relative(root, file)])
      fetches.set(normal.key, seen)
    }
  }

  const clashes = [...fetches].filter(([, fns]) => fns.size > 1)
    .map(([key, fns]) => `${key}: ${[...fns].map(([fn, files]) => `${fn} in ${files.join(', ')}`).join(' | ')}`)
  assert.deepEqual(clashes, [])
  assert.ok(fetches.size > 20, 'the pattern still finds the app\'s queries')
})
