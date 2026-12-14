import { STUDIO_FONTS } from './types.ts'
import { googleStylesheetUrl } from '../brandFonts.ts'
import type { FontSource, UploadedFont } from '../brandFonts.ts'

// Weights each family offers on Google Fonts. One stylesheet per family, so a
// family that fails to load leaves the others alone.
const FAMILY_AXES: Record<(typeof STUDIO_FONTS)[number], string> = {
  Inter: ':wght@100..900',
  Poppins: ':wght@100;200;300;400;500;600;700;800;900',
  Montserrat: ':wght@100..900',
  'Playfair Display': ':wght@400..900',
  'DM Serif Display': '',
  Roboto: ':wght@100..900',
  Lato: ':wght@100;300;400;700;900',
  Oswald: ':wght@200..700',
  'Bebas Neue': '',
  'Space Grotesk': ':wght@300..700',
  Merriweather: ':wght@300;400;700;900',
  'Archivo Black': '',
}

/** The Google Fonts stylesheet address for one Studio family. */
export function fontStylesheetUrl(family: string): string | null {
  if (!(family in FAMILY_AXES)) return null
  const axes = FAMILY_AXES[family as keyof typeof FAMILY_AXES]
  return `https://fonts.googleapis.com/css2?family=${encodeURIComponent(family).replace(/%20/g, '+')}${axes}&display=swap`
}

const stylesheets = new Map<string, Promise<void>>()

// Resolves when the family's @font-face rules are in the page; before that,
// document.fonts.load finds nothing to load and answers at once.
function addStylesheet(href: string): Promise<void> {
  const known = stylesheets.get(href)
  if (known) return known
  const loaded = new Promise<void>((resolve) => {
    const link = document.createElement('link')
    link.rel = 'stylesheet'
    link.href = href
    link.onload = () => resolve()
    link.onerror = () => resolve()
    document.head.appendChild(link)
  })
  stylesheets.set(href, loaded)
  return loaded
}

/**
 * Where to find the brand kit's own fonts: its families' sources, the
 * workspace's uploaded files, and how to read a file's bytes (through the API,
 * so the storage bucket needn't allow cross-origin font loads).
 */
export interface BrandFontContext {
  sources: FontSource[]
  uploads: UploadedFont[]
  readFile: (font: UploadedFont) => Promise<ArrayBuffer>
}

const faces = new Map<string, Promise<void>>()

// Adds one uploaded file to the page as a FontFace. A file that fails to load
// leaves the family to its fallback.
function addUploadedFace(font: UploadedFont, readFile: BrandFontContext['readFile']): Promise<void> {
  const known = faces.get(font.id)
  if (known) return known
  const loaded = (async () => {
    if (typeof FontFace === 'undefined' || !document.fonts) return
    try {
      const face = new FontFace(font.family, await readFile(font), { weight: String(font.weight), style: font.style })
      await face.load()
      document.fonts.add(face)
    } catch {
      faces.delete(font.id)
    }
  })()
  faces.set(font.id, loaded)
  return loaded
}

/** How the page gets a family: uploaded files, or a Google Fonts stylesheet. */
export function fontPlan(family: string, brand?: Pick<BrandFontContext, 'sources' | 'uploads'>):
  { kind: 'upload'; files: UploadedFont[] } | { kind: 'stylesheet'; href: string } | null {
  const source = brand?.sources.find((s) => s.family.toLowerCase() === family.toLowerCase())
  if (source?.source === 'upload') {
    return { kind: 'upload', files: (brand?.uploads ?? []).filter((u) => u.family.toLowerCase() === family.toLowerCase()) }
  }
  const studio = fontStylesheetUrl(family)
  if (studio) return { kind: 'stylesheet', href: studio }
  if (source?.source === 'google' && source.weights?.length) {
    return { kind: 'stylesheet', href: googleStylesheetUrl({ family: source.family, weights: source.weights, italic: !!source.italic }) }
  }
  return null
}

/**
 * Loads the families and waits until the browser can draw them, or until the
 * timeout: a slow font network should not hold the editor, and canvas text
 * drawn before a font arrives falls back to the system face. +brand+ lets it
 * load the brand kit's uploaded and Google families too.
 */
export async function ensureFonts(
  families: string[], weights: number[] = [400, 700], timeoutMs = 4000, brand?: BrandFontContext,
): Promise<void> {
  if (typeof document === 'undefined') return
  const ready = families.map(async (family) => {
    const plan = fontPlan(family, brand)
    if (!plan) return
    if (plan.kind === 'upload') {
      if (brand) await Promise.all(plan.files.map((file) => addUploadedFace(file, brand.readFile)))
      return
    }
    await addStylesheet(plan.href)
    if (!document.fonts?.load) return
    await Promise.all(weights.map((weight) => document.fonts.load(`${weight} 32px "${family}"`).catch(() => [])))
  })
  await Promise.race([
    Promise.all(ready),
    new Promise((resolve) => setTimeout(resolve, timeoutMs)),
  ])
}
