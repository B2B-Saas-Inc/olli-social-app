// The shape of a Studio template, as the server's Studio::TemplateSchema stores it.
// Colours are hex or a palette token such as "palette.primary"; fonts are
// "heading", "body" or a family name from STUDIO_FONTS.

export const STUDIO_FONTS = [
  'Inter', 'Poppins', 'Montserrat', 'Playfair Display', 'DM Serif Display', 'Roboto',
  'Lato', 'Oswald', 'Bebas Neue', 'Space Grotesk', 'Merriweather', 'Archivo Black',
] as const

export const PALETTE_KEYS = ['primary', 'secondary', 'accent', 'text', 'background'] as const
export type PaletteKey = (typeof PALETTE_KEYS)[number]
export type Palette = Record<PaletteKey, string>

export interface StudioFonts {
  heading: string
  body: string
}

export type StudioBackground =
  | { type: 'solid'; color: string }
  | { type: 'gradient'; colors: string[]; angle: number }

export interface StudioCanvas {
  width: number
  height: number
  background: StudioBackground
}

interface LayerBase {
  id: string
  name?: string
  x: number
  y: number
  width: number
  height: number
  rotation: number
  opacity: number
  field?: string
}

export interface TextStyle {
  font: string
  size: number
  min_size: number
  weight: number
  italic: boolean
  color: string
  align: 'left' | 'center' | 'right'
  vertical_align: 'top' | 'middle' | 'bottom'
  line_height: number
  letter_spacing: number
  transform: 'none' | 'uppercase' | 'lowercase'
  max_lines: number
  background?: string
}

export interface TextLayer extends LayerBase {
  type: 'text'
  text: string
  style: TextStyle
}

export interface ImageLayer extends LayerBase {
  type: 'image'
  fit: 'cover' | 'contain'
  radius: number
  asset_id?: string
  brand?: 'logo'
  placeholder?: string
}

export interface ShapeLayer extends Omit<LayerBase, 'field'> {
  type: 'shape'
  shape: 'rect' | 'ellipse' | 'line'
  fill?: string
  radius: number
  stroke?: { color: string; width: number }
}

export type StudioLayer = TextLayer | ImageLayer | ShapeLayer

export interface StudioField {
  key: string
  label: string
  kind: 'text' | 'long_text' | 'image'
  hint?: string
  max_chars?: number
}

export interface StudioDefinition {
  schema_version: number
  canvas: StudioCanvas
  palette: Palette
  fonts: StudioFonts
  caption?: { text: string; field: 'caption' }
  layers: StudioLayer[]
  fields: StudioField[]
}

export interface StudioBrandKit {
  palette: Palette
  fonts: StudioFonts
  logo_asset_id: string | null
  configured: boolean
}

export type StudioTemplateStatus = 'extracting' | 'ready' | 'failed'

export interface StudioTemplate {
  id: string
  name: string
  status: StudioTemplateStatus
  failure_reason: string | null
  use_brand_kit: boolean
  renders_count: number
  last_used_at: string | null
  /** Where the post's creative sat in the screenshot: [x0, y0, x1, y1] as fractions. */
  source_box: [number, number, number, number] | null
  created_by_id: string | null
  created_by_name: string | null
  created_at: string
  updated_at: string
  thumbnail_url: string | null
  source_image_url: string | null
  definition?: StudioDefinition | null
}

export interface StudioRender {
  id: string
  values: FillValues
  asset_id: string
  studio_template_id: string
  created_by_id: string | null
  created_at: string
  image_url: string | null
}

/** What the person typed or picked, by field key. */
export type FillValue = string | { asset_id: string }
export type FillValues = Record<string, FillValue>
