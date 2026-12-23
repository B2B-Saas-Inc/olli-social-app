/** Which of Harper's findings suit a social post. See README.md. */

export type IssueKind = 'spelling' | 'grammar' | 'style'

/** Text to put in place of [start, end). Empty removes it. */
export interface Issue {
  start: number
  end: number
  kind: IssueKind
  rule: string
  problem: string
  message: string
  fixes: string[]
}

/** One finding as Harper reports it, with every fix written as a full replacement. */
export interface Finding {
  rule: string
  kind: string
  start: number
  end: number
  message: string
  fixes: string[]
}

/** Correct for an essay, wrong for a post: tone, house style and typography. */
const OFF = [
  'AsSoonAsPossible', 'AvoidCurses', 'BoringWords', 'Dashes', 'DotInitialisms', 'EllipsisLength', 'FillerWords',
  'FootInchMinuteSecondSymbols', 'Gonna', 'Gotta', 'NoFrenchSpaces', 'NumericRangeEnDash', 'OxfordComma',
  'SentenceCapitalization', 'Spaces', 'UseEllipsisCharacter', 'Wanna',
]

/** Turns off OFF and every rule that spells out an abbreviation, such as FYI. */
export function ruleSettings(descriptions: Record<string, string>): Record<string, boolean> {
  const settings: Record<string, boolean> = {}
  for (const [rule, description] of Object.entries(descriptions)) {
    if (rule.startsWith('Expand') || /^Expands an initialism/.test(description)) settings[rule] = false
  }
  for (const rule of OFF) settings[rule] = false
  return settings
}

/** Words that posts use and Harper's dictionary lacks. */
export const SOCIAL_WORDS = (
  'Olli Zapier Canva Notion Figma Shopify HubSpot Bluesky TikTok Mastodon Substack Patreon ChatGPT OpenAI Anthropic Perplexity ' +
  'lol lmao omg btw imo imho tbh ngl fyi idk dm dms rt ama tldr icymi fomo yolo gm ty thx pls plz ppl u ur bc tho til tfw smh irl afaik ' +
  'gonna wanna gotta kinda sorta dunno lemme gimme yall vibe vibes hashtag hashtags reel reels repost reposts reposted emoji emojis ' +
  'collab collabs promo promos webinar webinars onboarding solopreneur solopreneurs creatorpreneur UGC SaaS B2B B2C CTA CTAs SEO KPI KPIs ROI'
).split(' ')

const SKIP = [
  /\bhttps?:\/\/\S+/gi,
  /\b[\w.+-]+@[\w-]+\.[\w.-]+/g,
  /\b(?:[a-z0-9-]+\.)+(?:com|co|io|ai|app|dev|net|org|social|me|ly|gg|tv)\b(?:\/\S*)?/gi,
  /[@#][\p{L}\p{N}_][\p{L}\p{N}_.-]*/gu,
  /\{\{?[^{}]*\}?\}/g,
]

export interface Range { start: number; end: number }

/** Links, addresses, handles, hashtags and fill-in fields, which are not prose. */
export function skippedRanges(text: string): Range[] {
  return SKIP.flatMap((pattern) => [...text.matchAll(pattern)].map((m) => ({ start: m.index, end: m.index + m[0].length })))
}

const touches = (a: Range, b: Range) => a.start < b.end && b.start < a.end

/** How many letters differ between two words. */
export function editDistance(a: string, b: string): number {
  let row = Array.from({ length: b.length + 1 }, (_, i) => i)
  for (let i = 1; i <= a.length; i++) {
    const next = [i]
    for (let j = 1; j <= b.length; j++) {
      next.push(Math.min((row[j] ?? 0) + 1, (next[j - 1] ?? 0) + 1, (row[j - 1] ?? 0) + (a[i - 1] === b[j - 1] ? 0 : 1)))
    }
    row = next
  }
  return row[b.length] ?? 0
}

/** A guess far from what was typed is noise, and can be an insulting word. */
function isCloseGuess(typed: string, guess: string): boolean {
  const allowed = typed.length <= 4 ? 1 : 2
  return editDistance(typed.toLowerCase().replace(/[’']/g, ''), guess.toLowerCase().replace(/[’']/g, '')) <= allowed
}

function kindOf(finding: Finding): IssueKind {
  if (finding.kind === 'Spelling' || finding.kind === 'Typo') return 'spelling'
  if (['Enhancement', 'Readability', 'Redundancy', 'Style', 'WordChoice', 'Regionalism'].includes(finding.kind)) {
    return finding.rule === 'ModalOf' ? 'grammar' : 'style'
  }
  return 'grammar'
}

function toIssue(text: string, finding: Finding): Issue | null {
  const { rule, start, end } = finding
  const problem = text.slice(start, end)
  const issue: Issue = {
    start, end, rule, problem, kind: kindOf(finding),
    message: finding.message.replace(/`([^`]*)`/g, '“$1”'),
    fixes: [...new Set(finding.fixes)].filter((fix) => fix !== problem),
  }
  // "It's not aggression, it's confidence": right as it is. "Its" can only be
  // meant where something owns the next word, never at the start of a clause.
  if (rule === 'ItsPossessive' && /(?:^|[.,;:!?…—–\-\n"“”(])\s*$/.test(text.slice(0, start))) return null
  if (rule === 'TheMy' && /^your\s+the$/i.test(problem)) {
    const the = problem.slice(4)
    return { ...issue, message: 'Did you mean “you’re”?', fixes: [(problem.startsWith('Y') ? "You're" : "you're") + the] }
  }
  if (rule === 'SpellCheck') {
    issue.fixes = issue.fixes.filter((fix) => isCloseGuess(problem, fix))
    issue.message = issue.fixes.length > 0 ? 'Possible spelling mistake.' : 'Not in the dictionary.'
  }
  issue.fixes = issue.fixes.slice(0, 3)
  return issue
}

/** Harper's findings as the issues to show, in reading order and without overlaps. */
export function toIssues(text: string, findings: Finding[]): Issue[] {
  const skipped = skippedRanges(text)
  const issues: Issue[] = []
  for (const finding of [...findings].sort((a, b) => a.start - b.start || b.end - a.end)) {
    if (skipped.some((range) => touches(range, finding))) continue
    const issue = toIssue(text, finding)
    const last = issues[issues.length - 1]
    if (issue && !(last && touches(last, issue))) issues.push(issue)
  }
  return issues
}

/** Moves issues found in one version of the text to the next, dropping those the edit touched. */
export function carryIssues(issues: Issue[], before: string, after: string): Issue[] {
  if (before === after) return issues
  const most = Math.min(before.length, after.length)
  let prefix = 0
  while (prefix < most && before[prefix] === after[prefix]) prefix++
  let suffix = 0
  while (suffix < most - prefix && before[before.length - 1 - suffix] === after[after.length - 1 - suffix]) suffix++
  const shift = after.length - before.length
  return issues.flatMap((issue) => {
    if (issue.end < prefix) return [issue]
    if (issue.start > before.length - suffix) return [{ ...issue, start: issue.start + shift, end: issue.end + shift }]
    return []
  })
}

/** Harper's dialects by number: American, British, Australian, Canadian, Indian. */
export function dialectFor(language: string): number {
  const region = language.toUpperCase().split('-')[1] ?? ''
  if (region === 'AU' || region === 'NZ') return 2
  if (region === 'CA') return 3
  if (region === 'IN') return 4
  return ['GB', 'IE', 'ZA'].includes(region) ? 1 : 0
}
