// Link in bio: the page's shape as the API sends it, the palettes the server draws
// it with (kept in step with BioPages::Themes), and small helpers.

import { fallbackStack, familyStack, type FontSource } from './brandFonts.ts'

export type BioKind = 'link' | 'header' | 'social'
export type BioShape = 'rounded' | 'pill' | 'square'
export type FixedPreset = 'light' | 'dark' | 'warm' | 'mono' | 'bold'
/** "brand" is drawn from the company's brand kit. */
export type BioPreset = FixedPreset | 'brand'
export type BioButtonStyle = 'solid' | 'outline' | 'soft' | 'shadow'
export type BioIconStyle = 'plain' | 'outline' | 'filled' | 'brand'

export interface BioTheme {
  preset: BioPreset
  shape: BioShape
  button_style: BioButtonStyle
  icon_style: BioIconStyle
  /** Show the company logo above the name while the page has no picture of its own. */
  show_logo: boolean
}

export interface BioItem {
  id: string
  kind: BioKind
  title: string
  url: string | null
  network: string | null
  position: number
  enabled: boolean
  highlighted: boolean
  starts_at: string | null
  ends_at: string | null
  disabled_reason: string | null
  visible: boolean
}

/** What the sign-up form says. */
export interface BioFormText {
  enabled: boolean
  heading: string
  message: string
  button: string
  thanks: string
}

/** The sign-up form as the API sends it. The webhook and the count are for admins only. */
export interface BioForm extends BioFormText {
  webhook_url?: string | null
  webhook_secret?: string
  signups_count?: number
}

export interface BioSignup {
  id: string
  name: string
  email: string
  created_at: string
  webhook_status: 'pending' | 'delivered' | 'failed' | null
  webhook_error: string | null
  webhook_attempts: number
}

export interface BioSignupList {
  data: BioSignup[]
  meta: { total: number; page: number; has_more: boolean }
}

export interface BioPage {
  id: string
  handle: string
  status: 'draft' | 'published' | 'disabled'
  display_name: string
  bio: string
  theme: BioTheme
  /** The company's brand as this page would draw it. */
  brand: {
    configured: boolean
    logo_url: string | null
    fonts: { heading: string; body: string }
    /** Where each font comes from, so the editor can load it. Missing on older responses. */
    font_sources?: { heading: FontSource; body: FontSource }
    colors: BioPalette
  }
  noindex: boolean
  avatar_asset_id: string | null
  avatar_url: string | null
  short_link_domain_id: string | null
  url: string | null
  custom_domain: boolean
  live: boolean
  disabled_reason: string | null
  footer: boolean
  form: BioForm
  limits: { max_links: number | null; scheduling: boolean; analytics_days: number | null }
  items: BioItem[]
}

/** A connected social account the member can put on the page as a profile icon. */
export interface BioProfile {
  id: string
  network: string
  platform: string
  name: string
  handle: string | null
  account_type: 'personal' | 'organization'
  avatar_url: string | null
  /** The profile's address, or null where Olli can't work it out. */
  url: string | null
}

const sameAddress = (a: string, b: string) => a.trim().toLowerCase().replace(/\/+$/, '') === b.trim().toLowerCase().replace(/\/+$/, '')

/** Whether the page already has this profile: the same network, at the same address when it has one. */
export function profileOnPage(items: Pick<BioItem, 'kind' | 'network' | 'url'>[], profile: Pick<BioProfile, 'network' | 'url'>): boolean {
  return items.some(
    (item) => item.kind === 'social' && item.network === profile.network && (!profile.url || (!!item.url && sameAddress(item.url, profile.url))),
  )
}

export interface BioPageEnvelope {
  data: BioPage | null
  domain: string | null
  suggestion: string | null
}

export interface BioItemInput {
  kind?: BioKind
  title?: string
  url?: string | null
  network?: string | null
  enabled?: boolean
  highlighted?: boolean
  starts_at?: string | null
  ends_at?: string | null
}

export interface BioPageInput {
  handle?: string
  display_name?: string
  bio?: string
  status?: 'draft' | 'published'
  noindex?: boolean
  avatar_asset_id?: string | null
  short_link_domain_id?: string | null
  theme?: Partial<BioTheme>
  form?: Partial<BioFormText> & { webhook_url?: string; rotate_secret?: boolean }
}

export const BIO_FORM_LIMITS = { heading: 80, message: 300, button: 30, thanks: 200 } as const

// The same shape the server accepts (BioSignup::EMAIL_FORMAT): something@something.tld, no spaces or odd marks.
const EMAIL = /^[^@\s,;<>"()[\]\\]+@[^@\s,;<>"()[\]\\]+\.[^@\s,;<>"()[\]\\]{2,}$/

/** What is wrong with a name and email, field by field. Empty when both are fine. */
export function signupProblems(name: string, email: string): { name?: string; email?: string } {
  const problems: { name?: string; email?: string } = {}
  if (!name.trim()) problems.name = 'Enter your name.'
  else if (name.trim().length > 100) problems.name = 'That name is too long.'
  const address = email.trim()
  if (!address) problems.email = 'Enter your email address.'
  else if (address.length > 254 || !EMAIL.test(address)) problems.email = "That doesn't look like an email address."
  return problems
}

/** Why a webhook address can't be used, checked before the server looks it up. Blank is fine: it turns the webhook off. */
export function webhookProblem(raw: string): string | null {
  const url = raw.trim()
  if (!url) return null
  if (url.length > 2048) return 'That address is too long.'
  let parsed: URL
  try {
    parsed = new URL(url)
  } catch {
    return "That doesn't look like a web address."
  }
  if (parsed.protocol !== 'https:') return 'The address must start with https://.'
  if (parsed.username || parsed.password) return "The address can't contain a username or password."
  if (parsed.port && parsed.port !== '443') return 'The address must use the standard https port.'
  return null
}

export const WEBHOOK_STATUS: Record<NonNullable<BioSignup['webhook_status']>, { label: string; variant: 'default' | 'secondary' | 'destructive' }> = {
  pending: { label: 'Sending', variant: 'secondary' },
  delivered: { label: 'Sent', variant: 'default' },
  failed: { label: 'Not sent', variant: 'destructive' },
}

export interface BioAnalytics {
  days: number
  since: string
  limit_days: number | null
  totals: { views: number; visitors: number; clicks: number; click_rate: number }
  daily: { date: string; views: number; clicks: number }[]
  sources: { name: string; count: number }[]
  countries: { name: string | null; count: number }[]
  devices: { name: string; count: number }[]
  links: { id: string; title: string; url: string | null; clicks: number }[]
}

export interface BioPalette {
  label: string
  bg: string
  text: string
  muted: string
  button_bg: string
  button_text: string
  border: string
  highlight_bg: string
  highlight_text: string
}

export const BIO_PRESETS: Record<FixedPreset, BioPalette> = {
  light: { label: 'Light', bg: '#FFFFFF', text: '#111827', muted: '#4B5563', button_bg: '#F3F4F6', button_text: '#111827', border: '#D1D5DB', highlight_bg: '#111827', highlight_text: '#FFFFFF' },
  dark: { label: 'Dark', bg: '#0B0F1A', text: '#F9FAFB', muted: '#CBD5E1', button_bg: '#1F2937', button_text: '#F9FAFB', border: '#374151', highlight_bg: '#F9FAFB', highlight_text: '#0B0F1A' },
  warm: { label: 'Warm', bg: '#FBF3E8', text: '#3B2412', muted: '#6B4F3A', button_bg: '#FFFFFF', button_text: '#3B2412', border: '#E7D3B8', highlight_bg: '#B4441B', highlight_text: '#FFFFFF' },
  mono: { label: 'Mono', bg: '#EDEDED', text: '#000000', muted: '#3D3D3D', button_bg: '#FFFFFF', button_text: '#000000', border: '#000000', highlight_bg: '#000000', highlight_text: '#FFFFFF' },
  bold: { label: 'Bold', bg: '#2F2BE0', text: '#FFFFFF', muted: '#E0E7FF', button_bg: '#FFFFFF', button_text: '#1E1B8F', border: '#FFFFFF', highlight_bg: '#FDE047', highlight_text: '#1E1B8F' },
}

export const BIO_BUTTON_STYLES: { value: BioButtonStyle; label: string }[] = [
  { value: 'solid', label: 'Solid' },
  { value: 'outline', label: 'Outline' },
  { value: 'soft', label: 'Soft' },
  { value: 'shadow', label: 'Shadow' },
]

export const BIO_ICON_STYLES: { value: BioIconStyle; label: string; hint: string }[] = [
  { value: 'outline', label: 'Ring', hint: 'A ring around each icon' },
  { value: 'filled', label: 'Filled', hint: 'The page\'s button colours' },
  { value: 'brand', label: 'Network colours', hint: 'Each network in its own colour' },
  { value: 'plain', label: 'Plain', hint: 'Just the icon' },
]

/** The colours a preset is drawn in. "Your brand" takes the server's reading of the kit. */
export function paletteFor(preset: BioPreset, brand: BioPage['brand'] | undefined): BioPalette {
  if (preset === 'brand') return brand?.configured ? brand.colors : BIO_PRESETS.light
  return BIO_PRESETS[preset] ?? BIO_PRESETS.light
}

// Colour working, the same as BioPages::Themes, so the preview matches the page.

function channels(hex: string): [number, number, number] {
  const value = hex.replace('#', '')
  return [0, 2, 4].map((i) => parseInt(value.slice(i, i + 2), 16)) as [number, number, number]
}

export function luminance(hex: string): number {
  const [r, g, b] = channels(hex).map((c) => {
    const v = c / 255
    return v <= 0.03928 ? v / 12.92 : ((v + 0.055) / 1.055) ** 2.4
  }) as [number, number, number]
  return 0.2126 * r + 0.7152 * g + 0.0722 * b
}

export function contrast(first: string, second: string): number {
  const [high, low] = [luminance(first), luminance(second)].sort((a, b) => b - a) as [number, number]
  return Math.round(((high + 0.05) / (low + 0.05)) * 100) / 100
}

/** `weight` of the first colour with the rest of the second. */
export function mix(first: string, second: string, weight: number): string {
  const one = channels(first)
  const two = channels(second)
  return '#' + one.map((a, i) => Math.round(a * weight + two[i]! * (1 - weight)).toString(16).padStart(2, '0')).join('').toUpperCase()
}

/** A faint wash of the text colour, or none where it would leave the text hard to read. */
export function tint(colors: Pick<BioPalette, 'text' | 'bg'>): string {
  const wash = mix(colors.text, colors.bg, 0.08)
  return contrast(colors.text, wash) >= 4.5 ? wash : colors.bg
}

export interface ButtonLook { fill: string; text: string; edge: string; width: string; shadow: string }

/** How a link button of `style` is drawn on a page with these colours. */
export function buttonLook(colors: BioPalette, style: BioButtonStyle): ButtonLook {
  switch (style) {
    case 'outline':
      return { fill: 'transparent', text: colors.text, edge: colors.text, width: '2px', shadow: 'none' }
    case 'soft':
      return { fill: tint(colors), text: colors.text, edge: 'transparent', width: '1px', shadow: 'none' }
    case 'shadow':
      return { fill: colors.button_bg, text: colors.button_text, edge: colors.text, width: '2px', shadow: `4px 4px 0 ${colors.text}` }
    default:
      return {
        fill: colors.button_bg, text: colors.button_text, width: '1px', shadow: 'none',
        edge: contrast(colors.button_bg, colors.bg) >= 1.5 ? colors.button_bg : colors.border,
      }
  }
}

/** Black or white, whichever reads better on `color`, as BioPages::Themes.on. */
export function onColor(color: string): string {
  return contrast(color, '#FFFFFF') >= contrast(color, '#000000') ? '#FFFFFF' : '#000000'
}

export interface HighlightLook { fill: string; text: string; edge: string; shadow: string }

/**
 * A link that stands out: always visibly different from the page's ordinary
 * buttons. The highlight colour, unless that is close to what an ordinary button
 * sits on, and then the text colour or the background. Mirrors BioPages::Themes.highlight.
 */
export function highlightLook(colors: BioPalette, style: BioButtonStyle): HighlightLook {
  const against = style === 'solid' || style === 'shadow' ? colors.button_bg : colors.bg
  const fill = [colors.highlight_bg, colors.text, colors.bg].find((candidate) => contrast(candidate, against) >= 2) ?? colors.text
  const text = fill === colors.highlight_bg ? colors.highlight_text : onColor(fill)
  return style === 'shadow'
    ? { fill, text, edge: colors.text, shadow: `4px 4px 0 ${colors.text}` }
    : { fill, text, edge: fill, shadow: `0 0 0 3px ${colors.bg}, 0 0 0 5px ${fill}` }
}

/**
 * The CSS font stack a page uses for a brand font, the same as BioPages::Fonts:
 * the font itself, which the page serves from its own address, then system
 * fonts of the same kind while it loads or if it cannot.
 */
export function fontStack(name: string | undefined, category?: string): string {
  const condensed = 'Impact,"Arial Narrow","Helvetica Neue",Arial,sans-serif'
  const special: Record<string, string> = {
    'Archivo Black': '"Arial Black","Helvetica Neue",Arial,sans-serif',
    'Bebas Neue': condensed, Oswald: condensed,
    'Playfair Display': fallbackStack('serif'), 'DM Serif Display': fallbackStack('serif'), Merriweather: fallbackStack('serif'),
  }
  if (name && name in special) return `"${name}",${special[name]}`
  return familyStack(name, category)
}

export const BIO_SHAPES: { value: BioShape; label: string; radius: string }[] = [
  { value: 'rounded', label: 'Rounded', radius: '14px' },
  { value: 'pill', label: 'Pill', radius: '999px' },
  { value: 'square', label: 'Square', radius: '2px' },
]

export const BIO_NETWORKS: Record<string, string> = {
  instagram: 'Instagram', tiktok: 'TikTok', linkedin: 'LinkedIn', x: 'X', facebook: 'Facebook', threads: 'Threads',
  bluesky: 'Bluesky', youtube: 'YouTube', snapchat: 'Snapchat', pinterest: 'Pinterest', whatsapp: 'WhatsApp',
  spotify: 'Spotify', github: 'GitHub', twitch: 'Twitch', email: 'Email', website: 'Website',
}

/** Names for the sources the server records. */
export const SOURCE_LABELS: Record<string, string> = {
  ...BIO_NETWORKS, google: 'Google', bing: 'Bing', duckduckgo: 'DuckDuckGo', yahoo: 'Yahoo', other: 'Other sites', direct: 'Direct or unknown',
}

export const DEVICE_LABELS: Record<string, string> = { mobile: 'Phone', tablet: 'Tablet', desktop: 'Computer', other: 'Other' }

export function radiusFor(shape: BioShape): string {
  return BIO_SHAPES.find((s) => s.value === shape)?.radius ?? '14px'
}

/** The address with ?s= added, the way the app shows it for each network's bio. */
export function addressFor(page: Pick<BioPage, 'url'>, network: string): string | null {
  if (!page.url) return null
  const tag: Record<string, string> = { instagram: 'ig', tiktok: 'tiktok', linkedin: 'linkedin', x: 'x', facebook: 'facebook', threads: 'threads', youtube: 'youtube', bluesky: 'bluesky' }
  const value = tag[network]
  return value ? `${page.url}${page.url.includes('?') ? '&' : '?'}s=${value}` : page.url
}

/** Whether a handle looks right before asking the server (it has the final say). */
export function handleProblem(raw: string): string | null {
  const handle = raw.trim().replace(/^@/, '').toLowerCase()
  if (handle.length < 3 || handle.length > 30) return 'Use 3 to 30 characters.'
  if (!/^[a-z0-9][a-z0-9_-]*[a-z0-9]$/.test(handle)) return 'Use letters, numbers, - and _, starting and ending with a letter or number.'
  return null
}

/** An <input type="datetime-local"> value from an ISO time, in the person's zone. */
export function toLocalInput(iso: string | null): string {
  if (!iso) return ''
  const date = new Date(iso)
  if (Number.isNaN(date.getTime())) return ''
  const pad = (n: number) => String(n).padStart(2, '0')
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`
}

/** An ISO time from a datetime-local value, or null when empty. */
export function fromLocalInput(value: string): string | null {
  if (!value) return null
  const date = new Date(value)
  return Number.isNaN(date.getTime()) ? null : date.toISOString()
}

/** The ids in the order they have after moving one. */
export function moveId(ids: string[], from: number, to: number): string[] {
  if (from === to || from < 0 || to < 0 || from >= ids.length || to >= ids.length) return ids
  const next = [...ids]
  const [id] = next.splice(from, 1)
  if (id === undefined) return ids
  next.splice(to, 0, id)
  return next
}

/** Where an item's schedule puts it now: live, waiting to start, or finished. */
export function scheduleState(item: Pick<BioItem, 'starts_at' | 'ends_at'>, now = Date.now()): 'live' | 'upcoming' | 'ended' {
  if (item.starts_at && new Date(item.starts_at).getTime() > now) return 'upcoming'
  if (item.ends_at && new Date(item.ends_at).getTime() <= now) return 'ended'
  return 'live'
}

export function percent(part: number, whole: number): string {
  return whole ? `${Math.round((part * 100) / whole)}%` : '0%'
}
