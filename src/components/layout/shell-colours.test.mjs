// Spec 18.1, phase 0: no indigo classes or raw hex colours remain in the shell.
// The shell takes its colours from the design-system tokens only.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readdirSync, readFileSync } from 'node:fs'
import { join } from 'node:path'

const here = new URL('.', import.meta.url).pathname
const files = [
  ...readdirSync(here)
    .filter((name) => /\.(tsx|ts|css)$/.test(name))
    .map((name) => join(here, name)),
  join(here, '../../index.css'),
]

test('the shell uses no indigo classes and no raw hex colours', () => {
  for (const file of files) {
    const source = readFileSync(file, 'utf8')
    assert.doesNotMatch(source, /\bindigo-\d/, `${file} uses an indigo class`)
    assert.doesNotMatch(source, /#[0-9a-fA-F]{3,8}\b(?![\w-])/, `${file} has a raw hex colour`)
  }
})
