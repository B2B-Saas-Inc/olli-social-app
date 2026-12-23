import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { createBinaryModuleFromUrl } from 'harper.js'
import { createEngine } from './engine.ts'
import { carryIssues, dialectFor, editDistance, type Issue } from './rules.ts'

// The real checker, so these also show what a new version of it changes.
const wasm = readFileSync(new URL('../../../node_modules/harper.js/dist/harper_wasm_slim_bg.wasm', import.meta.url))
const binary = createBinaryModuleFromUrl(`data:application/wasm;base64,${wasm.toString('base64')}`, 'slim')
const check = createEngine(binary, 0)

const problems = async (text: string, words: string[] = []) => (await check(text, words)).issues.map((i) => i.problem)
async function fixAll(text: string): Promise<string> {
  const { issues } = await check(text, [])
  return issues.reduceRight((t, i) => (i.fixes[0] === undefined ? t : t.slice(0, i.start) + i.fixes[0] + t.slice(i.end)), text)
}

test('corrects common spelling and grammar mistakes', async () => {
  const pairs: [string, string][] = [
    ['We will announce it tommorow.', 'We will announce it tomorrow.'],
    ['I could of went home.', 'I could have went home.'],
    ['The company lost it\'s way.', 'The company lost its way.'],
    ['He is taller then me.', 'He is taller than me.'],
    ['We has alot of news.', 'We have a lot of news.'],
    ['I read the the email.', 'I read the email.'],
    ['Your the best team ever.', 'You\'re the best team ever.'],
  ]
  for (const [wrong, right] of pairs) assert.equal(await fixAll(wrong), right)
})

test('leaves "it\'s" alone at the start of a clause', async () => {
  for (const text of ["It's not aggression, it's confidence.", 'It’s not aggression, it’s confidence.', "It's confidence."]) {
    assert.deepEqual(await problems(text), [])
  }
})

test('leaves links, handles, hashtags and fields alone', async () => {
  assert.deepEqual(await problems('We are live at https://ollisocial.com/prcing and ollisocial.com, thanks to @janesmth and #buildinpublik, {{frstname}}!'), [])
})

test('leaves the tone of a post alone', async () => {
  assert.deepEqual(await problems("shipped it today. honestly? thought it'd break lol. FYI we're gonna sleep now... red, white and blue"), [])
  assert.deepEqual(await problems('We connected LinkedIn, Bluesky, TikTok and Instagram to Olli Social. ChatGPT posts via Zapier.'), [])
})

test('never guesses a word far from what was typed', async () => {
  const { issues } = await check('The Finnish word for Christmas Eve is jouluaatto.', [])
  assert.deepEqual(issues.map((i) => [i.problem, i.fixes]), [['jouluaatto', []]])
})

test('accepts added words, and forgets them when they are gone', async () => {
  const text = 'The Finnish word for Christmas Eve is jouluaatto.'
  assert.deepEqual(await problems(text, ['jouluaatto']), [])
  assert.deepEqual(await problems(text), ['jouluaatto'])
})

test('does not check other languages', async () => {
  for (const text of [
    'Hoy hemos pasado la mañana en el huerto con toda la familia y ha sido un día precioso.',
    'Heute haben wir den ganzen Tag im Garten verbracht und es war wunderschön.',
    'Aujourd’hui nous avons passé la journée dans le jardin avec toute la famille.',
    'Tänään vietimme koko päivän puutarhassa ja se oli aivan ihanaa.',
  ]) assert.deepEqual(await check(text, []), { english: false, issues: [] })
})

test('places issues correctly after emoji', async () => {
  const text = '😀 We 👩‍👩‍👧 recieve treats every day.'
  const issue = (await check(text, [])).issues.find((i) => i.rule === 'SpellCheck')
  assert.ok(issue)
  assert.equal(text.slice(issue.start, issue.end), 'recieve')
})

test('uses the spelling of the reader\'s country', async () => {
  const british = createEngine(binary, dialectFor('en-GB'))
  assert.deepEqual((await british('We organised a colourful programme at the theatre.', [])).issues, [])
  assert.deepEqual(['en-US', 'en', 'en-IE', 'en-AU', 'en-CA', 'en-IN', 'fi-FI'].map(dialectFor), [0, 0, 1, 2, 3, 4, 0])
})

test('issues move with the text around them and go when edited', () => {
  const issue: Issue = { start: 4, end: 7, kind: 'spelling', rule: 'SpellCheck', problem: 'teh', message: '', fixes: ['the'] }
  assert.deepEqual(carryIssues([issue], 'Pet teh cat', 'Oh, pet teh cat').map((i) => i.start), [8])
  assert.deepEqual(carryIssues([issue], 'Pet teh cat', 'Pet teh cats'), [issue])
  assert.deepEqual(carryIssues([issue], 'Pet teh cat', 'Pet tehn cat'), [])
  assert.deepEqual(carryIssues([issue], 'Pet teh cat', 'Pet the cat'), [])
  assert.equal(editDistance('recieve', 'receive'), 2)
})
