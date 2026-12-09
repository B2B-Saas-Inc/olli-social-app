import { STUDIO_FONTS } from './types.ts'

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
 * Loads the families and waits until the browser can draw them, or until the
 * timeout: a slow font network should not hold the editor, and canvas text
 * drawn before a font arrives falls back to the system face.
 */
export async function ensureFonts(families: string[], weights: number[] = [400, 700], timeoutMs = 4000): Promise<void> {
  if (typeof document === 'undefined') return
  const ready = families.map(async (family) => {
    const href = fontStylesheetUrl(family)
    if (!href) return
    await addStylesheet(href)
    if (!document.fonts?.load) return
    await Promise.all(weights.map((weight) => document.fonts.load(`${weight} 32px "${family}"`).catch(() => [])))
  })
  await Promise.race([
    Promise.all(ready),
    new Promise((resolve) => setTimeout(resolve, timeoutMs)),
  ])
}
