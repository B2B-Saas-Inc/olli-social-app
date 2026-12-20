// The shape of a Studio template, as the server's Studio::TemplateSchema stores it.
// Colours are hex or a palette token such as "palette.primary"; fonts are
// "heading", "body" or a family name from STUDIO_FONTS.

import type { FontSource, UploadedFont } from '../brandFonts.ts'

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

/** Insets from each edge, in canvas pixels, that text and pictures keep inside. */
export interface SafeArea {
  top: number
  right: number
  bottom: number
  left: number
}

export interface StudioCanvas {
  width: number
  height: number
  background: StudioBackground
  safe_area?: SafeArea
}

/**
 * How a text or image layer takes words or a picture from an RSS item.
 * Text: any text with {{tokens}}, e.g. "By {{author}}". Image: "{{image}}".
 * When a token is unknown or empty, if_empty says what shows: the template's
 * own content (sample, the default) or nothing (hide).
 */
export interface FeedBinding {
  bind?: string
  if_empty?: 'sample' | 'hide'
  /** True lets the layer run past the safe area, e.g. a full-bleed photo. */
  ignore_safe_area?: boolean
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

export interface TextLayer extends LayerBase, FeedBinding {
  type: 'text'
  text: string
  style: TextStyle
}

export interface ImageLayer extends LayerBase, FeedBinding {
  type: 'image'
  fit: 'cover' | 'contain'
  /** The point of the picture kept in view when it is cropped or placed: 0 to 1, centre by default. */
  focus?: { x: number; y: number }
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

/**
 * The design at another of the standard post shapes ("1:1", "4:5", "9:16",
 * "16:9"), with its own canvas and layers. Fields, palette, fonts and the
 * post text are shared with the main design. See src/lib/studio/sizes.ts.
 */
export interface StudioSize {
  key: string
  canvas: StudioCanvas
  layers: StudioLayer[]
}

export interface StudioDefinition {
  schema_version: number
  canvas: StudioCanvas
  palette: Palette
  fonts: StudioFonts
  caption?: { text: string; field: 'caption'; bind?: string }
  layers: StudioLayer[]
  fields: StudioField[]
  /** The other standard shapes. A shape not listed follows the main design until it is saved. */
  sizes?: StudioSize[]
}

export interface StudioBrandKit {
  palette: Palette
  /** Family names: any Google Fonts family, or one the workspace uploaded. */
  fonts: StudioFonts
  /** Where each of the kit's fonts comes from. */
  font_sources: { heading: FontSource; body: FontSource }
  /** Every font file the workspace has uploaded. */
  uploaded_fonts: UploadedFont[]
  logo_asset_id: string | null
  /** The kit's logo, else the company logo from Company settings. */
  logo_url: string | null
  configured: boolean
}

export type StudioTemplateStatus = 'extracting' | 'ready' | 'failed'

/**
 * How a template was started: read from a screenshot, designed by Olli from a
 * description (prompt), built by hand (blank), brought in from Figma, or
 * designed by the agents for one post (agent).
 */
export type StudioTemplateOrigin = 'screenshot' | 'prompt' | 'blank' | 'figma' | 'agent'

export interface StudioTemplate {
  id: string
  name: string
  status: StudioTemplateStatus
  origin: StudioTemplateOrigin
  /** The description a "prompt" template was designed from. */
  prompt: string | null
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

/**
 * What the person typed or picked, by field key: text, a Library image, an
 * RSS item's picture, or "hidden" when a feed item had nothing for the layer.
 */
export type FillValue = string | { asset_id: string } | { feed_item_id: string } | { hidden: true }
export type FillValues = Record<string, FillValue>

/** An RSS item as Studio's {{tokens}} read it (GET studio/feed_items). */
export interface StudioFeedItem {
  id: string
  feed_id: string
  feed_name: string | null
  title: string | null
  description: string | null
  link: string
  author: string | null
  published_at: string | null
  has_image: boolean
}
