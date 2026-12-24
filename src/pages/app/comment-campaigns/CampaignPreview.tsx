import { NetworkLogo, AccountBadge } from '@/components/social/NetworkLogo'
import { PersonAvatar } from '@/components/social/PersonAvatar'
import { networkName } from '@/lib/social'
import { cn } from '@/lib/utils'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import { conversation, type CampaignInput } from '@/utils/commentCampaigns'

const PERSON = 'Alex'

/** What someone sees: their comment and the public reply on the post, then the private messages. */
export function CampaignPreview({ draft, platform, accountName, accountHandle, avatarUrl, publicReplies }: {
  draft: CampaignInput
  platform: string | null | undefined
  accountName: string | null
  accountHandle?: string | null
  avatarUrl?: string | null
  publicReplies: string[]
}) {
  // Until an account is chosen, or while it has no picture, the business stands in for it.
  const business = useWorkspaceStore((s) => s.currentWorkspace)
  const shownAs = accountName || business?.name || 'Your account'
  const name = (platform === 'instagram' && accountHandle?.replace(/^@/, '')) || shownAs
  const ours = (size: 'sm' | 'md') => <AccountBadge platform={null} name={shownAs} avatarUrl={avatarUrl || business?.logo_url} size={size} />
  const bubbles = conversation(draft, platform)

  return (
    <div className="mt-3 overflow-hidden rounded-lg border border-border-default bg-surface-raised text-sm text-text-primary">
      <div className="space-y-3 p-4">
        <p className="text-text-secondary">On your post</p>
        <div className="flex gap-2.5">
          <PersonAvatar name={PERSON} />
          <p className="min-w-0 break-words pt-1"><span className="font-semibold">{PERSON}</span> {draft.keywords[0] ?? 'Your keyword'}</p>
        </div>
        {publicReplies[0] && (
          <div className="ml-10 flex gap-2.5">
            {ours('sm')}
            <div className="min-w-0 space-y-1">
              <p className="break-words"><span className="font-semibold">{name}</span> {publicReplies[0]}</p>
              {publicReplies.length > 1 && (
                <p className="text-text-secondary">Or: {publicReplies.slice(1).map((reply) => `“${reply}”`).join(', ')}</p>
              )}
            </div>
          </div>
        )}
      </div>

      <div className="border-t border-border-default bg-surface-muted">
        <div className="flex items-center gap-3 border-b border-border-default bg-surface-raised px-4 py-3">
          {ours('md')}
          <div className="min-w-0 flex-1">
            <p className="truncate font-semibold">{name}</p>
            <p className="text-text-secondary">{platform ? `${networkName(platform)} message` : 'Private message'}</p>
          </div>
          {platform && <NetworkLogo platform={platform} className="h-5 w-5" />}
        </div>
        <ol className="space-y-3 p-4">
          {bubbles.map((bubble, i) => {
            const theirs = bubble.from === 'them'
            return (
              <li key={i} className={cn('flex items-end gap-2', theirs && 'flex-row-reverse')}>
                {theirs ? <PersonAvatar name={PERSON} className="h-6 w-6" /> : ours('sm')}
                <div className="min-w-0 max-w-[82%]">
                  {bubble.note && <p className="mb-1 text-xs text-text-secondary">{bubble.note}</p>}
                  <p className={cn('whitespace-pre-wrap break-words rounded-2xl px-3 py-2',
                    theirs ? 'rounded-br-md bg-fill-brand-subtle' : 'rounded-bl-md border border-border-default bg-surface-raised')}>
                    <span className="sr-only">{theirs ? 'They write: ' : 'You send: '}</span>
                    {bubble.text || 'Your message'}
                  </p>
                </div>
              </li>
            )
          })}
        </ol>
      </div>
    </div>
  )
}
