// Short links in Compose: which links a network's version will shorten, what
// the post then counts as, and where each link goes. The server decides for
// real when it publishes (app/services/short_links); this follows the same
// rule, and spec/fixtures/short_links/links.json holds the cases both pass.
import type { SocialPlatform } from '@/types'

export const UTM_PARAMETERS = [
  'utm_source', 'utm_medium', 'utm_campaign', 'utm_term', 'utm_content', 'utm_marketing_tactic',
  'utm_source_platform', 'utm_creative_format', 'utm_id',
] as const
export type UtmParameter = (typeof UTM_PARAMETERS)[number]
export interface UtmSetting { value: string; override: boolean }

/** What each parameter is for, in Settings and Compose. */
export const UTM_HINTS: Record<UtmParameter, string> = {
  utm_source: 'Who sent the visit, such as meta or linkedin',
  utm_medium: 'The kind of traffic, such as organic or paid',
  utm_campaign: 'The campaign',
  utm_term: 'A keyword',
  utm_content: 'Which post, to tell posts apart',
  utm_marketing_tactic: 'The tactic, such as organic or prospecting',
  utm_source_platform: 'The network, such as instagram or threads',
  utm_creative_format: 'The format, such as video or carousel',
  utm_id: 'An id for each link; {link_id} gives every short link its own UUID',
}

/** The workspace's settings, as GET /short_link_settings returns them. */
export interface ShortLinkSettings {
  enabled: boolean
  default_host: string | null
  host: string | null
  shorten_by_default: boolean
  domain_id: string | null
  utm: Record<UtmParameter, UtmSetting>
  utm_fields: Record<string, string>
  branded_domains_allowed: boolean
}

/**
 * One post's choice: shorten at all (unset follows the workspace), links left
 * long, and its own values for some UTM parameters.
 */
export interface LinkChoice { shorten?: boolean; skip: string[]; utm?: Partial<Record<UtmParameter, UtmSetting>> }
export const emptyLinkChoice = (): LinkChoice => ({ skip: [] })

const PATTERN = /https?:\/\/[^\s<>"]+/gi
const TRAILING = /[.,;:!?'’”»]+$/
export const MAX_LINK_LENGTH = 2048
export const CODE_LENGTH = 7
const PRIVATE_SUFFIXES = ['.local', '.localhost', '.internal', '.lan', '.home', '.corp', '.test', '.invalid', '.example']

export const UTM_NETWORKS: Record<SocialPlatform, string> = {
  linkedin: 'linkedin', twitter: 'x', facebook: 'facebook', instagram: 'instagram', threads: 'threads', bluesky: 'bluesky', youtube: 'youtube',
}
export const UTM_COMPANIES: Record<SocialPlatform, string> = {
  linkedin: 'linkedin', twitter: 'x', facebook: 'meta', instagram: 'meta', threads: 'meta', bluesky: 'bluesky', youtube: 'google',
}

export interface FoundLink { url: string; start: number; end: number }

function trim(url: string): string {
  for (;;) {
    let trimmed = url.replace(TRAILING, '')
    const opens = trimmed.split('(').length, closes = trimmed.split(')').length
    if (trimmed.endsWith(')') && opens < closes) trimmed = trimmed.slice(0, -1)
    if (trimmed === url) return trimmed
    url = trimmed
  }
}

/** Each web link in text, in order. */
export function findLinks(text: string): FoundLink[] {
  return [...text.matchAll(PATTERN)].map((match) => {
    const url = trim(match[0])
    return { url, start: match.index, end: match.index + url.length }
  })
}

export function replaceLinks(text: string, replace: (url: string) => string | null): string {
  let out = '', last = 0
  for (const link of findLinks(text)) {
    out += text.slice(last, link.start) + (replace(link.url) ?? link.url)
    last = link.end
  }
  return out + text.slice(last)
}

export type LongReason = 'off' | 'skipped' | 'too_long' | 'not_public' | 'already_short'

export const LONG_REASONS: Record<LongReason, string> = {
  off: 'Shortening is off for this post',
  skipped: 'Left long',
  too_long: 'Too long to shorten',
  not_public: 'Not a public web address',
  already_short: 'Already a short link',
}

function publicHost(host: string): boolean {
  if (host === 'localhost' || !host.includes('.') || PRIVATE_SUFFIXES.some((suffix) => host.endsWith(suffix))) return false
  if (host.startsWith('[')) return false
  return !/^\d{1,3}(\.\d{1,3}){3}$/.test(host)
}

/** Why a link can never be shortened, or null. shortHosts: Olli's and workspaces' own domains. */
export function refusal(url: string, shortHosts: string[] = []): LongReason | null {
  if (url.length > MAX_LINK_LENGTH) return 'too_long'
  let parsed: URL
  try { parsed = new URL(url) } catch { return 'not_public' }
  if (!/^https?:$/.test(parsed.protocol) || !parsed.hostname || parsed.username || parsed.password) return 'not_public'
  const host = parsed.hostname.toLowerCase()
  if (!publicHost(host)) return 'not_public'
  if (shortHosts.includes(host)) return 'already_short'
  return null
}

export interface LinkPlan {
  active: boolean
  host: string | null
  reason: (url: string) => LongReason | null
}

/** What one version of a post does with its links. */
export function linkPlan(settings: ShortLinkSettings | null | undefined, choice: LinkChoice = emptyLinkChoice()): LinkPlan {
  const host = settings?.enabled ? settings.host : null
  const shorten = choice.shorten ?? settings?.shorten_by_default ?? true
  const active = !!host && shorten
  const shortHosts = [settings?.default_host, settings?.host].filter((h): h is string => !!h)
  return {
    active,
    host,
    reason: (url) => {
      if (!active) return 'off'
      if (choice.skip.includes(url)) return 'skipped'
      return refusal(url, shortHosts)
    },
  }
}

function withShortLinks(text: string, plan: LinkPlan, code: string, known: Record<string, string> = {}): string {
  if (!plan.active || !plan.host) return text
  const placeholder = `https://${plan.host}/${code}`
  return replaceLinks(text, (url) => (plan.reason(url) ? null : known[url] ?? placeholder))
}

/** text as the network will count it: each shortened link at a short link's length. */
export const countedText = (text: string, plan: LinkPlan): string => withShortLinks(text, plan, 'x'.repeat(CODE_LENGTH))

/** text as a preview shows it: each short link by its address in known, or its shape while it is being made. */
export const shortenedText = (text: string, plan: LinkPlan, known?: Record<string, string>): string => withShortLinks(text, plan, '•'.repeat(CODE_LENGTH), known)

/** The account a network's preview and links stand for: its company page, or else the first. */
export function previewAccount<T extends { platform: SocialPlatform; account_type?: string | null }>(accounts: T[], platform: SocialPlatform): T | null {
  const own = accounts.filter((account) => account.platform === platform)
  return own.find((account) => account.account_type === 'organization') ?? own[0] ?? null
}

/** The links in posts, each once, with why it stays long (null when it is shortened). */
export function linksIn(posts: string[], plan: LinkPlan): { url: string; reason: LongReason | null }[] {
  const urls = [...new Set(posts.flatMap((post) => findLinks(post).map((link) => link.url)))]
  return urls.map((url) => ({ url, reason: plan.reason(url) }))
}

/** The workspace's UTM parameters with the post's own values over them. */
export function effectiveUtm(settings: ShortLinkSettings, choice?: LinkChoice): Record<UtmParameter, UtmSetting> {
  return { ...settings.utm, ...choice?.utm }
}

/** Fields in braces that the server does not know. */
export function unknownFields(value: string, fields: Record<string, string>): string[] {
  return [...value.matchAll(/\{([a-z_]+)\}/g)].map((m) => m[1] ?? '').filter((field) => !(field in fields))
}

const TOKEN = /\{([a-z_]+)\}/g
const clean = (value: string) => value.trim().toLowerCase().replace(/\s+/g, '-').slice(0, 100)

/** What Compose knows about a post before it is sent. */
export interface PreviewContext {
  workspace: string
  author: string
  /** The chosen campaign, its title null until it loads; unset when there is none. */
  campaign?: { id: string; title: string | null }
  accounts: { id: string; platform: SocialPlatform; name: string; account_type?: string | null }[]
  workspaceId: string
}

/** Stands in a preview for a value that only exists once the post is sent. */
export const SET_ON_PUBLISH = 'set-when-published'

/** The values for a preview's fields. platform: null for the original, which goes to several. */
export function previewValues(context: PreviewContext, platform: SocialPlatform | null): Record<string, string> {
  const accounts = context.accounts.filter((account) => account.platform === platform)
  const perNetwork = 'per-network'
  return {
    network: platform ? UTM_NETWORKS[platform] : perNetwork,
    network_company: platform ? UTM_COMPANIES[platform] : perNetwork,
    account: !platform ? perNetwork : (accounts.length === 1 && accounts[0]?.name) || SET_ON_PUBLISH,
    campaign: context.campaign ? context.campaign.title ?? SET_ON_PUBLISH : '',
    campaign_id: context.campaign?.id ?? '',
    workspace: context.workspace,
    author: context.author,
    post_id: SET_ON_PUBLISH,
    publish_date: SET_ON_PUBLISH,
    link_id: SET_ON_PUBLISH,
  }
}

/**
 * Where a short link sends people. A field not in values is left as written; a
 * parameter whose value comes out empty is left out, as the server does.
 */
export function taggedUrl(destination: string, utm: Partial<Record<UtmParameter, UtmSetting>>, values: Record<string, string | null | undefined>): string {
  let parsed: URL
  try { parsed = new URL(destination) } catch { return destination }
  for (const name of UTM_PARAMETERS) {
    const own = utm[name]
    if (!own) continue
    const value = own.value.replace(TOKEN, (token, field: string) => (field in values ? clean(values[field] ?? '') : token)).trim().slice(0, 100)
    if (!value || (parsed.searchParams.has(name) && !own.override)) continue
    parsed.searchParams.set(name, value)
  }
  return parsed.toString().replace(/%7B([a-z_]+)%7D/gi, '{$1}')
}

// ── The workspace's settings, for counting outside React ──

let known: ShortLinkSettings | null = null
export function rememberShortLinkSettings(settings: ShortLinkSettings | null): void { known = settings }
export const knownShortLinkSettings = (): ShortLinkSettings | null => known
