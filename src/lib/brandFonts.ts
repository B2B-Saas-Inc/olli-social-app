// The brand kit's fonts: any Google Fonts family, or one the workspace
// uploaded. Pure functions for the font picker and the upload form; loading
// fonts into the page is src/lib/studio/fonts.ts.

export type FontCategory = 'sans-serif' | 'serif' | 'display' | 'handwriting' | 'monospace'

/** One family in the Google Fonts catalog (GET brand_kit/google_fonts). */
export interface GoogleFont {
  family: string
  category: FontCategory
  weights: number[]
  italic: boolean
}

/** One uploaded font file: a weight and style of a family. */
export interface UploadedFont {
  id: string
  family: string
  weight: number
  style: 'normal' | 'italic'
  category: FontCategory
  format: 'woff2' | 'woff' | 'ttf' | 'otf'
  size_bytes: number | null
  /** API path for the bytes, for the FontFace API. */
  file_path: string
  created_at: string
}

/** Where a brand kit font comes from, as the server reads it. */
export interface FontSource {
  family: string
  source: 'upload' | 'google'
  category: FontCategory
  weights?: number[]
  italic?: boolean
}

export const FONT_CATEGORIES: { value: FontCategory; label: string }[] = [
  { value: 'sans-serif', label: 'Sans serif' },
  { value: 'serif', label: 'Serif' },
  { value: 'display', label: 'Display' },
  { value: 'handwriting', label: 'Handwriting' },
  { value: 'monospace', label: 'Monospace' },
]

export const FONT_WEIGHTS = [100, 200, 300, 400, 500, 600, 700, 800, 900] as const
export const WEIGHT_NAMES: Record<number, string> = {
  100: 'Thin', 200: 'Extra light', 300: 'Light', 400: 'Regular', 500: 'Medium',
  600: 'Semibold', 700: 'Bold', 800: 'Extra bold', 900: 'Black',
}

export const FONT_EXTENSIONS = ['woff2', 'woff', 'ttf', 'otf'] as const
export const MAX_FONT_BYTES = 5 * 1024 * 1024

const SANS = 'system-ui,-apple-system,"Segoe UI",Roboto,Helvetica,Arial,sans-serif'
const SERIF = 'Georgia,"Times New Roman",serif'
const MONO = 'ui-monospace,SFMono-Regular,Menlo,Consolas,monospace'

/** The system fonts that stand in for a category, as BrandFonts::Library.fallback. */
export function fallbackStack(category: string | undefined): string {
  if (category === 'serif') return SERIF
  if (category === 'monospace') return MONO
  return SANS
}

/** A family name safe inside a quoted CSS string. */
export function cssFamily(name: string): string {
  return name.replace(/["'\\<>;{}\n\r]/g, '').replace(/\s+/g, ' ').trim()
}

/** The CSS font-family value for a family: the font, then its fallbacks. */
export function familyStack(name: string | undefined, category?: string): string {
  const family = name ? cssFamily(name) : ''
  return family ? `"${family}",${fallbackStack(category)}` : SANS
}

/**
 * The Google Fonts stylesheet for a family, asking only for faces it has:
 * every upright weight, and italic 400 and 700 where it has italics.
 */
export function googleStylesheetUrl(font: Pick<GoogleFont, 'family' | 'weights' | 'italic'>): string {
  const weights = [...new Set(font.weights)].sort((a, b) => a - b)
  const pairs = weights.map((w) => `0,${w}`)
  if (font.italic) for (const w of [400, 700]) if (weights.includes(w)) pairs.push(`1,${w}`)
  const family = encodeURIComponent(font.family).replace(/%20/g, '+')
  const axes = pairs.length ? `:ital,wght@${pairs.join(';')}` : ''
  return `https://fonts.googleapis.com/css2?family=${family}${axes}&display=swap`
}

function normalize(text: string): string {
  return text.toLowerCase().replace(/[^a-z0-9]+/g, ' ').trim()
}

/**
 * Catalog families matching a search, best first: the exact name, then names
 * that start with it, then names with a word that starts with it, then any
 * name containing it. Within each, the catalog's own order (most popular
 * first) is kept. An empty search lists the most popular.
 */
export function searchFonts<T extends { family: string }>(catalog: T[], query: string, limit = 50): T[] {
  const wanted = normalize(query)
  if (!wanted) return catalog.slice(0, limit)
  const squeezed = wanted.replace(/ /g, '')
  const ranked: { font: T; rank: number; index: number }[] = []
  catalog.forEach((font, index) => {
    const name = normalize(font.family)
    let rank = -1
    if (name === wanted || name.replace(/ /g, '') === squeezed) rank = 0
    else if (name.startsWith(wanted)) rank = 1
    else if (name.split(' ').some((word) => word.startsWith(wanted))) rank = 2
    else if (name.includes(wanted) || name.replace(/ /g, '').includes(squeezed)) rank = 3
    if (rank >= 0) ranked.push({ font, rank, index })
  })
  return ranked.sort((a, b) => a.rank - b.rank || a.index - b.index).slice(0, limit).map((r) => r.font)
}

/** One uploaded family and its files, lightest upright first. */
export interface UploadedFamily {
  family: string
  category: FontCategory
  faces: UploadedFont[]
}

/** Uploaded files grouped by family, matched without regard to case as the server does. */
export function groupUploads(uploads: UploadedFont[]): UploadedFamily[] {
  const families = new Map<string, UploadedFamily>()
  for (const font of uploads) {
    const key = font.family.toLowerCase()
    const known = families.get(key)
    if (known) known.faces.push(font)
    else families.set(key, { family: font.family, category: font.category, faces: [font] })
  }
  for (const family of families.values()) {
    family.faces.sort((a, b) => (a.style === b.style ? a.weight - b.weight : a.style === 'normal' ? -1 : 1))
  }
  return [...families.values()].sort((a, b) => a.family.localeCompare(b.family))
}

export interface PickerOption {
  family: string
  source: 'upload' | 'google'
  category: FontCategory
}

/**
 * What the picker lists for a search: the workspace's uploads first, then
 * Google families. A Google family with an uploaded family's name is left
 * out, because the kit uses the upload for that name.
 */
export function pickerOptions(query: string, uploads: UploadedFont[], catalog: GoogleFont[], limit = 60): PickerOption[] {
  const uploaded = searchFonts(groupUploads(uploads), query, limit)
    .map((f): PickerOption => ({ family: f.family, source: 'upload', category: f.category }))
  const taken = new Set(uploaded.map((f) => f.family.toLowerCase()))
  const google = searchFonts(catalog.filter((f) => !taken.has(f.family.toLowerCase())), query, limit)
    .map((f): PickerOption => ({ family: f.family, source: 'google', category: f.category }))
  return [...uploaded, ...google].slice(0, limit)
}

const WEIGHT_WORDS: [RegExp, number][] = [
  [/^(thin|hairline)$/, 100],
  [/^(extra|ultra)light$/, 200],
  [/^light$/, 300],
  [/^(regular|normal|book|roman)$/, 400],
  [/^medium$/, 500],
  [/^(semi|demi)bold$/, 600],
  [/^bold$/, 700],
  [/^(extra|ultra)bold$/, 800],
  [/^(black|heavy)$/, 900],
]

/**
 * A family, weight and style read from a font's file name, to fill in the
 * upload form: "AcmeSans-SemiBoldItalic.woff2" is Acme Sans, 600, italic.
 * The weight and style are read from the end of the name, one weight at
 * most, so "ArchivoBlack-Regular" stays Archivo Black.
 */
export function guessFace(filename: string): { family: string; weight: number; style: 'normal' | 'italic' } {
  const base = filename.replace(/\.[a-z0-9]+$/i, '').replace(/\[[^\]]*\]/g, '').replace(/[-_]?VariableFont.*$/i, '')
  const words = base
    .replace(/([a-z])([A-Z])/g, '$1 $2')
    .replace(/[-_.]+/g, ' ')
    .split(/\s+/)
    .filter(Boolean)
  let weight: number | null = null
  let style: 'normal' | 'italic' = 'normal'
  while (words.length > 1) {
    const last = (words[words.length - 1] ?? '').toLowerCase()
    const before = words.length > 2 ? words[words.length - 2] ?? '' : ''
    if (last === 'italic' || last === 'oblique') { style = 'italic'; words.pop(); continue }
    if (weight !== null) break
    const pair = before ? WEIGHT_WORDS.find(([re]) => re.test((before + last).toLowerCase())) : undefined
    if (pair && /^(extra|ultra|semi|demi)$/i.test(before)) { weight = pair[1]; words.splice(-2); continue }
    const single = WEIGHT_WORDS.find(([re]) => re.test(last))
    if (single) { weight = single[1]; words.pop(); continue }
    break
  }
  return { family: words.join(' '), weight: weight ?? 400, style }
}

/** Why a file can't be uploaded as a font, or null. The server checks the bytes too. */
export function fontFileProblem(file: { name: string; size: number }): string | null {
  const extension = file.name.split('.').pop()?.toLowerCase() ?? ''
  if (!(FONT_EXTENSIONS as readonly string[]).includes(extension)) return 'Choose a WOFF2, WOFF, TTF or OTF font file.'
  if (file.size > MAX_FONT_BYTES) return 'A font file can be at most 5 MB.'
  if (file.size === 0) return 'That file is empty.'
  return null
}

/** "Bold italic", "Regular": how a face is named in the list. */
export function faceLabel(font: Pick<UploadedFont, 'weight' | 'style'>): string {
  const weight = WEIGHT_NAMES[font.weight] ?? String(font.weight)
  if (font.style !== 'italic') return weight
  return font.weight === 400 ? 'Italic' : `${weight} italic`
}

/**
 * Where a family would come from if the kit used it, as BrandFonts::Library
 * resolves it: an upload of that name first, then the Google catalog. Null
 * when it is neither, or the catalog has not loaded.
 */
export function sourceFor(family: string, uploads: UploadedFont[], catalog: GoogleFont[] | undefined): FontSource | null {
  const wanted = family.toLowerCase()
  const upload = uploads.find((f) => f.family.toLowerCase() === wanted)
  if (upload) return { family: upload.family, source: 'upload', category: upload.category }
  const google = catalog?.find((f) => f.family.toLowerCase() === wanted)
  if (google) return { family: google.family, source: 'google', category: google.category, weights: google.weights, italic: google.italic }
  return null
}
