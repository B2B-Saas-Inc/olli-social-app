// Several drafts, one per network (as the writer agents save them), staged in
// Compose as one post: the first network's text is the original and each other
// network gets its own version, with the company accounts on those networks
// chosen in Publish to.
import type { SocialPlatform } from '@/types'
import { COMPOSER_PLATFORMS, emptyComposer, setPlatformPosts, splitThread, type ComposerState } from './composer.ts'

export interface StagedDraft {
  id: string
  platform: string | null
  content: string
}

interface Account {
  id: string
  platform: string
  account_type?: string | null
}

const order = (platform: string | null) => {
  const index = COMPOSER_PLATFORMS.indexOf(platform as SocialPlatform)
  return index === -1 ? COMPOSER_PLATFORMS.length : index
}

/** The drafts as one post. The draft that holds the original comes first in the result's ids. */
export function stageDrafts(drafts: StagedDraft[]): { state: ComposerState; draftIds: string[]; platforms: SocialPlatform[] } {
  const sorted = [...drafts].sort((a, b) => order(a.platform) - order(b.platform))
  const [first, ...rest] = sorted
  if (!first) return { state: emptyComposer(), draftIds: [], platforms: [] }

  let state: ComposerState = { ...emptyComposer(), text: first.content }
  const platforms: SocialPlatform[] = []
  if (first.platform && COMPOSER_PLATFORMS.includes(first.platform as SocialPlatform)) platforms.push(first.platform as SocialPlatform)
  for (const draft of rest) {
    const platform = draft.platform as SocialPlatform
    // A second draft for a network already staged, or one with no network, can't have a tab of its own.
    if (!COMPOSER_PLATFORMS.includes(platform) || platforms.includes(platform)) continue
    state = setPlatformPosts(state, platform, platform === 'twitter' ? splitThread(draft.content) : [draft.content])
    platforms.push(platform)
  }
  return { state, draftIds: sorted.map((draft) => draft.id), platforms }
}

/**
 * The company accounts (organization pages) on these networks, never personal
 * profiles. missing: the networks with no company account to choose.
 */
export function companyAccounts(accounts: Account[], platforms: string[], usable: (account: Account) => boolean = () => true) {
  const ids = accounts
    .filter((account) => platforms.includes(account.platform) && account.account_type === 'organization' && usable(account))
    .map((account) => account.id)
  const missing = platforms.filter((platform) => !accounts.some((account) => ids.includes(account.id) && account.platform === platform))
  return { ids, missing }
}
