import { test } from 'node:test'
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { cleanPassage, rawScore, scorePassage, type Weights } from './aiScore.ts'

const weights: Weights = JSON.parse(readFileSync(new URL('./weights.json', import.meta.url), 'utf8'))

// The raw scores were read from the original font's ss03 letter spacing.
const HUMAN = "Spent the morning at the allotment. The slugs got half the lettuce again and my knees are not what they were, but the beans are up and Margaret from the next plot gave me a bag of rhubarb. Made a crumble when I got home. Too much sugar, burnt the top a bit, ate it anyway stood at the counter. Back tomorrow if the rain holds off, which it won't."
const AI = "In today's fast-paced digital landscape, building a strong brand is more important than ever. It's not just about selling products, it's about creating meaningful connections with your audience. By leveraging the power of authentic storytelling, businesses can foster trust, drive engagement, and unlock new opportunities for growth. Remember, consistency is key. Start small, stay focused, and watch your community thrive."
const SPANISH = 'Hoy hemos pasado la mañana en el huerto con toda la familia y ha sido un día precioso. Los tomates ya están rojos, las judías crecen muy rápido y mi abuela nos ha preparado una comida increíble con todo lo que recogimos. Volveremos el próximo sábado si no llueve, porque todavía queda mucho trabajo por hacer allí.'

test('scores match the original font', () => {
  assert.equal(rawScore(cleanPassage(HUMAN), weights), -873)
  assert.equal(rawScore(cleanPassage(AI), weights), 3567)
})

test('AI-style and human writing land on either side of 50', () => {
  const human = scorePassage(HUMAN, weights)
  const ai = scorePassage(AI, weights)
  assert.ok(human.status === 'scored' && !human.readsLikeAi && human.score < 50)
  assert.ok(ai.status === 'scored' && ai.readsLikeAi && ai.score >= 50)
})

test('curly apostrophes and line breaks do not change the score', () => {
  assert.deepEqual(scorePassage(AI.replace(/'/g, '’').replace(/\. /g, '.\n\n'), weights), scorePassage(AI, weights))
})

test('a short post gets no score', () => {
  assert.deepEqual(scorePassage("It's not aggression, it's confidence.", weights), { status: 'short', words: 5 })
  assert.deepEqual(scorePassage('', weights), { status: 'short', words: 0 })
})

test('only the first 160 words count', () => {
  const long = `${AI} ${AI} ${AI}`
  const result = scorePassage(long, weights)
  assert.ok(result.status === 'scored' && result.firstWordsOnly)
  assert.deepEqual(scorePassage(`${long} ${HUMAN}`, weights), result)
})

test('other languages and text without words get no score', () => {
  assert.deepEqual(scorePassage(SPANISH, weights), { status: 'unsupported' })
  assert.deepEqual(scorePassage('🎉 '.repeat(60), weights), { status: 'unsupported' })
})
