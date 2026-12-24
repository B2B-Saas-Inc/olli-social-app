import { test } from 'node:test'
import assert from 'node:assert/strict'
import { nextSort, sortRows } from './sortRows.ts'

const rows = [{ n: 'b', v: 2 }, { n: 'a', v: null }, { n: 'C', v: 10 }]

test('numbers sort as numbers, and a row with no reading stays last both ways', () => {
  assert.deepEqual(sortRows(rows, (r) => r.v, 'desc').map((r) => r.n), ['C', 'b', 'a'])
  assert.deepEqual(sortRows(rows, (r) => r.v, 'asc').map((r) => r.n), ['b', 'C', 'a'])
})

test('names sort without regard to capitals, and equal rows keep their order', () => {
  assert.deepEqual(sortRows(rows, (r) => r.n, 'asc').map((r) => r.n), ['a', 'b', 'C'])
  assert.deepEqual(sortRows(rows, () => 1, 'desc').map((r) => r.n), ['b', 'a', 'C'])
})

test('choosing the same column turns the order round', () => {
  assert.deepEqual(nextSort({ key: 'likes', direction: 'desc' }, 'likes', 'desc'), { key: 'likes', direction: 'asc' })
  assert.deepEqual(nextSort({ key: 'likes', direction: 'asc' }, 'name', 'asc'), { key: 'name', direction: 'asc' })
})
