import type { TextStyle } from './types.ts'

/** Width in pixels of text drawn at a font size; the canvas supplies it in the browser. */
export type MeasureText = (text: string, size: number) => number

export interface TextLayoutInput {
  text: string
  style: Pick<TextStyle, 'size' | 'min_size' | 'line_height' | 'letter_spacing' | 'max_lines'>
  width: number
  height: number
  measure: MeasureText
}

export interface TextLayout {
  lines: string[]
  size: number
  lineHeight: number
  letterSpacing: number
  /** True when text was cut and an ellipsis added. */
  truncated: boolean
}

const ELLIPSIS = '…'

/** How close the shrink search gets to the largest size that fits, in pixels. */
const SIZE_PRECISION = 0.25

/**
 * Fits text in a box the way the template's designer meant it: wrap at the
 * design size (the largest allowed); if it does not fit the box and
 * max_lines, find the largest size down to min_size that does; and only when
 * even min_size is too big, cut the last line with an ellipsis. Measuring is
 * the caller's: in the browser, the canvas with the template's own fonts, so
 * the preview and the export break lines in the same places.
 */
export function layoutText({ text, style, width, height, measure }: TextLayoutInput): TextLayout {
  const paragraphs = text.replace(/\r\n?/g, '\n').split('\n')
  const maxLines = style.max_lines > 0 ? style.max_lines : Infinity
  const minSize = Math.min(style.min_size, style.size)

  const attempt = (size: number): TextLayout | null => {
    const spacing = spacingAt(style, size)
    const lines = wrap(paragraphs, width, (t) => measured(measure, t, size, spacing))
    const lineHeight = size * style.line_height
    if (lines.length <= maxLines && lines.length * lineHeight <= height + 0.5) {
      return { lines, size, lineHeight, letterSpacing: spacing, truncated: false }
    }
    return null
  }

  const atDesign = attempt(style.size)
  if (atDesign) return atDesign
  let best = minSize < style.size ? attempt(minSize) : null
  if (best) {
    // Smaller text never needs more lines, so the sizes that fit run from
    // min_size up to some limit: search for it.
    let low = minSize
    let high = style.size
    while (high - low > SIZE_PRECISION) {
      const middle = (low + high) / 2
      const fits = attempt(middle)
      if (fits) {
        best = fits
        low = middle
      } else {
        high = middle
      }
    }
    const rounded = Math.floor(best.size / SIZE_PRECISION) * SIZE_PRECISION
    return (rounded >= minSize && rounded !== best.size ? attempt(rounded) : null) ?? best
  }

  const size = minSize
  const spacing = spacingAt(style, size)
  const lineHeight = size * style.line_height
  const widthAt = (t: string) => measured(measure, t, size, spacing)
  const lines = wrap(paragraphs, width, widthAt)
  const room = Math.max(1, Math.min(maxLines, Math.floor((height + 0.5) / lineHeight)))
  if (lines.length <= room) return { lines, size, lineHeight, letterSpacing: spacing, truncated: false }

  const kept = lines.slice(0, room)
  kept[room - 1] = withEllipsis(kept[room - 1] ?? '', width, widthAt)
  return { lines: kept, size, lineHeight, letterSpacing: spacing, truncated: true }
}

// Letter spacing is set at the design size and shrinks with the text.
function spacingAt(style: TextLayoutInput['style'], size: number): number {
  return style.size > 0 ? style.letter_spacing * (size / style.size) : style.letter_spacing
}

function measured(measure: MeasureText, text: string, size: number, spacing: number): number {
  const chars = Array.from(text).length
  return measure(text, size) + spacing * Math.max(0, chars - 1)
}

/** Greedy word wrap; a word wider than the box is split between characters. */
export function wrap(paragraphs: string[], width: number, widthOf: (text: string) => number): string[] {
  const lines: string[] = []
  for (const paragraph of paragraphs) {
    const words = paragraph.split(/ +/).filter((w) => w.length > 0)
    if (words.length === 0) {
      lines.push('')
      continue
    }
    let line = ''
    for (const word of words) {
      const candidate = line ? `${line} ${word}` : word
      if (widthOf(candidate) <= width) {
        line = candidate
        continue
      }
      if (line) lines.push(line)
      if (widthOf(word) <= width) {
        line = word
        continue
      }
      const pieces = breakWord(word, width, widthOf)
      lines.push(...pieces.slice(0, -1))
      line = pieces[pieces.length - 1] ?? ''
    }
    lines.push(line)
  }
  return lines
}

function breakWord(word: string, width: number, widthOf: (text: string) => number): string[] {
  const pieces: string[] = []
  let piece = ''
  for (const char of Array.from(word)) {
    if (piece && widthOf(piece + char) > width) {
      pieces.push(piece)
      piece = char
    } else {
      piece += char
    }
  }
  pieces.push(piece)
  return pieces
}

function withEllipsis(line: string, width: number, widthOf: (text: string) => number): string {
  const chars = Array.from(line.trimEnd())
  while (chars.length > 0 && widthOf(chars.join('') + ELLIPSIS) > width) chars.pop()
  return chars.join('').trimEnd() + ELLIPSIS
}
