import { PALETTE_KEYS, STUDIO_FONTS } from './types.ts'
import type { Palette, StudioBrandKit, StudioDefinition, StudioFonts, TextStyle } from './types.ts'

const TOKEN = /^palette\.(primary|secondary|accent|text|background)$/
const HEX = /^#(?:[0-9a-f]{3}|[0-9a-f]{6}|[0-9a-f]{8})$/i

export interface StudioTheme {
  palette: Palette
  fonts: StudioFonts
  logoAssetId: string | null
}

/**
 * The palette, fonts and logo a template is drawn with. "Use my brand" swaps
 * in the workspace kit; the kit only counts once an admin has set it up.
 */
export function themeFor(
  definition: Pick<StudioDefinition, 'palette' | 'fonts'>,
  brandKit: StudioBrandKit | null | undefined,
  useBrandKit: boolean,
): StudioTheme {
  if (useBrandKit && brandKit?.configured) {
    return { palette: brandKit.palette, fonts: brandKit.fonts, logoAssetId: brandKit.logo_asset_id }
  }
  return { palette: definition.palette, fonts: definition.fonts, logoAssetId: null }
}

/** A hex colour for a stored colour, or null for none. */
export function resolveColor(value: string | undefined | null, palette: Palette): string | null {
  if (!value) return null
  const token = TOKEN.exec(value)
  if (token) return palette[token[1] as keyof Palette] ?? null
  return HEX.test(value) ? value : null
}

/** The font family a text style asks for. */
export function resolveFont(ref: string, fonts: StudioFonts): string {
  if (ref === 'heading') return fonts.heading
  if (ref === 'body') return fonts.body
  return (STUDIO_FONTS as readonly string[]).includes(ref) ? ref : fonts.body
}

/** Every family a definition draws with, for loading before the first paint. */
export function fontsUsed(definition: Pick<StudioDefinition, 'layers'>, fonts: StudioFonts): string[] {
  const families = new Set<string>()
  for (const layer of definition.layers) {
    if (layer.type === 'text') families.add(resolveFont(layer.style.font, fonts))
  }
  return [...families]
}

/** The CSS font shorthand for canvas text. */
export function cssFont(style: Pick<TextStyle, 'italic' | 'weight'>, size: number, family: string): string {
  return `${style.italic ? 'italic ' : ''}${style.weight} ${round(size)}px "${family}", sans-serif`
}

export function applyTransform(text: string, transform: TextStyle['transform']): string {
  if (transform === 'uppercase') return text.toUpperCase()
  if (transform === 'lowercase') return text.toLowerCase()
  return text
}

/** A palette with every key a valid hex, keeping what is valid in the input. */
export function cleanPalette(raw: Partial<Record<string, string>>, fallback: Palette): Palette {
  const palette = { ...fallback }
  for (const key of PALETTE_KEYS) {
    const value = raw[key]
    if (value && HEX.test(value)) palette[key] = value.toUpperCase()
  }
  return palette
}

function round(n: number): number {
  return Math.round(n * 100) / 100
}
