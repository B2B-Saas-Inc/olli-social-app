import type { Draft, SocialAccount } from '@/types'

/**
 * Who decides on a waiting draft, from where the reader stands:
 * - mine: the agents wrote it for the reader, who approves or rejects it.
 * - automation: a held automation wrote it; an admin approves it.
 * - teammate: the agents wrote it for someone else, who approves it; an admin may only reject it.
 */
export type ApprovalKind = 'mine' | 'automation' | 'teammate'

export function approvalKind(draft: Pick<Draft, 'agent_run_id' | 'automation_run_id' | 'user'> & { user_id?: string }, userId?: string): ApprovalKind {
  if (draft.automation_run_id || !draft.agent_run_id) return 'automation'
  const authorId = draft.user?.id ?? draft.user_id
  return authorId && authorId === userId ? 'mine' : 'teammate'
}

/** The reader's own accounts a draft can go to on its network, their personal profile first. */
export function postingAccounts(accounts: SocialAccount[], platform: string | null | undefined): SocialAccount[] {
  return accounts
    .filter((account) => account.mine && account.destination && !account.needs_reconnect && account.platform === platform)
    .sort((a, b) => Number(a.account_type !== 'personal') - Number(b.account_type !== 'personal'))
}

/** What "Approve" does with the time: the suggested one, the next open slot, or one the reader picks. */
export type TimeChoice = 'suggested' | 'next_open_slot' | 'pick'

/** The `at` the approve endpoint takes for a choice, or null when the time picked is missing or past. */
export function approvalTime(choice: TimeChoice, picked: string, now: Date = new Date()): string | undefined | null {
  if (choice === 'suggested') return undefined
  if (choice === 'next_open_slot') return 'next_open_slot'
  const time = new Date(picked)
  if (!picked || Number.isNaN(time.getTime()) || time.getTime() <= now.getTime()) return null
  return time.toISOString()
}

/** "for you", "from an automation" or "for Dana Reyes", after the network's name. */
export function approvalByline(kind: ApprovalKind, authorName?: string | null): string {
  if (kind === 'mine') return 'for you'
  if (kind === 'automation') return 'from an automation'
  return `for ${authorName || 'a teammate'}`
}
