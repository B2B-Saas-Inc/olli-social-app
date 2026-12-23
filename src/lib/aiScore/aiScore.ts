/** How AI-written a passage reads, with Slop Sans's passage scorer. See README.md. */

export type Weights = Record<string, number>

export type AiScoreResult =
  | { status: 'short'; words: number }
  | { status: 'unsupported' }
  | { status: 'scored'; score: number; readsLikeAi: boolean; firstWordsOnly: boolean }

export const MIN_WORDS = 45
export const MAX_WORDS = 160
const MIN_SCORED_WORDS = 40
const LONGEST_PATTERN = 6

/** The scorer's published cutoff. It flagged 47 of 1,850 human passages. */
const CUTOFF = 1292
/** Spreads raw scores over 0 to 100, with the cutoff at 50. A display scale, not a probability. */
const SPREAD = 1000

// The scorer learned from English only, and other languages get meaningless scores.
const COMMON_ENGLISH = new Set(
  ('the a an and or but of to in on at for with from by as is are was were be been it its this that these those i you we they he she ' +
    'my your our their me us them not no do does did have has had will can just so if when what how who all more up out about').split(' '),
)
const MIN_ENGLISH_SHARE = 0.2

const wordsOf = (text: string) => text.trim().split(/\s+/).filter(Boolean)

/** The text as the scorer was trained to see it. */
export function cleanPassage(text: string): string {
  return wordsOf(text)
    .slice(0, MAX_WORDS)
    .join(' ')
    .replace(/’/g, "'")
    .replace(/\\n/g, ' ')
    .replace(/[0-9]+/g, '0')
    .replace(/[^a-zA-Z0 ,.'?!:;-]+/g, ' ')
    .replace(/ +/g, ' ')
    .trim()
}

/** Adds up the weight of every 1 to 6 character pattern in cleaned text. */
export function rawScore(cleaned: string, weights: Weights): number {
  const padded = ` ${cleaned} `
  let total = 0
  for (let start = 0; start < padded.length; start++) {
    const longest = Math.min(LONGEST_PATTERN, padded.length - start)
    for (let length = 1; length <= longest; length++) total += weights[padded.slice(start, start + length)] ?? 0
  }
  return total
}

export function isLongEnough(text: string): boolean {
  return wordsOf(text).length >= MIN_WORDS
}

export function scorePassage(text: string, weights: Weights): AiScoreResult {
  const words = wordsOf(text).length
  if (words < MIN_WORDS) return { status: 'short', words }

  const cleaned = cleanPassage(text)
  const scored = cleaned.toLowerCase().split(' ')
  const english = scored.filter((word) => COMMON_ENGLISH.has(word.replace(/[^a-z]/g, ''))).length
  if (scored.length < MIN_SCORED_WORDS || english / scored.length < MIN_ENGLISH_SHARE) return { status: 'unsupported' }

  const raw = rawScore(cleaned, weights)
  const readsLikeAi = raw >= CUTOFF
  const scaled = Math.round(100 / (1 + Math.exp((CUTOFF - raw) / SPREAD)))
  return {
    status: 'scored',
    // Rounding must not put a passage on the other side of 50 from its label.
    score: readsLikeAi ? Math.max(50, scaled) : Math.min(49, scaled),
    readsLikeAi,
    firstWordsOnly: words > MAX_WORDS,
  }
}
