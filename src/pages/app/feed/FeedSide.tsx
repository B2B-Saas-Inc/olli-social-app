import { useId } from 'react'
import { Link } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { PlusIcon, ScissorsIcon } from '@olli-social/icons/react'
import { feedApi, type FeedCounts, type FeedSettings, type FeedSourceType } from '@/api/feed'
import { Checkbox } from '@/components/ui/checkbox'
import toast from 'react-hot-toast'
import { apiErrorMessage } from '@/utils/apiError'

const SOURCES: { type: FeedSourceType; label: string; detail: string }[] = [
  { type: 'company_post', label: 'Company pages', detail: 'Posts published on connected company pages' },
  { type: 'member_post', label: "Members' own profiles", detail: "Posts published on members' own accounts" },
  { type: 'rss_item', label: 'RSS feeds', detail: 'New items, checked every hour' },
  { type: 'clip', label: 'Clipped', detail: 'From the extension or pasted here' },
]

const SETTINGS: { key: keyof FeedSettings; label: string }[] = [
  { key: 'approve_company_posts', label: 'Approve company page posts as they publish' },
  { key: 'hold_rss_items', label: 'Hold RSS items for an admin' },
  { key: 'hold_member_posts', label: "Hold members' own posts for an admin" },
]

function sourceCount(count?: { approved: number; pending: number }) {
  if (!count || (count.approved === 0 && count.pending === 0)) return 'None yet'
  const parts = []
  if (count.approved > 0) parts.push(`${count.approved} ${count.approved === 1 ? 'item' : 'items'}`)
  if (count.pending > 0) parts.push(`${count.pending} waiting`)
  return parts.join(', ')
}

function SectionTitle({ id, children }: { id: string; children: React.ReactNode }) {
  return (
    <h2 id={id} className="border-b border-border-subtle pb-3 text-lg font-semibold text-text-primary">
      {children}
    </h2>
  )
}

// The Feed's right-hand column (spec 6.1, 6.7): sources with their counts, how to
// clip from the browser, and the three approval settings (admins change them).
export function FeedSide({ workspaceId, counts, isAdmin }: { workspaceId: string; counts?: FeedCounts; isAdmin: boolean }) {
  const id = useId()
  const queryClient = useQueryClient()
  const settings = useQuery({ queryKey: ['feed-settings', workspaceId], queryFn: () => feedApi.settings(workspaceId) })

  const update = useMutation({
    mutationFn: (change: Partial<FeedSettings>) => feedApi.updateSettings(workspaceId, change),
    onSuccess: (data) => queryClient.setQueryData(['feed-settings', workspaceId], data),
    onError: (error) => toast.error(apiErrorMessage(error, 'The setting could not be saved.')),
  })

  return (
    <div className="flex flex-col gap-10">
      <section aria-labelledby={`${id}-sources`}>
        <SectionTitle id={`${id}-sources`}>Sources</SectionTitle>
        <ul>
          {SOURCES.map((source) => (
            <li key={source.type} className="flex items-start justify-between gap-4 border-b border-border-subtle py-3">
              <div>
                <p className="text-text-primary">{source.label}</p>
                <p className="text-sm text-text-tertiary">{source.detail}</p>
              </div>
              <p className="shrink-0 text-sm font-medium text-text-primary">{sourceCount(counts?.by_source_type?.[source.type])}</p>
            </li>
          ))}
        </ul>
        {isAdmin && (
          <Link to="/settings?tab=rss-feeds" className="mt-3 inline-flex items-center gap-2 text-sm font-medium text-text-link hover:underline">
            <PlusIcon size={16} aria-hidden /> Add an RSS feed
          </Link>
        )}
      </section>

      <section aria-labelledby={`${id}-extension`}>
        <h2 id={`${id}-extension`} className="text-lg font-semibold text-text-primary">Clip from any page</h2>
        <p className="mt-2 text-sm text-text-secondary">
          With the Olli extension, clip the page you are on, a passage you selected or an image. Right-click, or use the toolbar button.
        </p>
        {/* A drawing of the extension's clip panel, so members learn it exists (6.7). */}
        <figure className="mt-4 rounded-lg border border-border-default bg-surface-raised p-3 shadow-sm" aria-label="The extension's clip panel">
          <div className="flex items-center gap-2 text-sm font-medium text-text-primary">
            <span className="inline-flex h-6 w-6 items-center justify-center rounded bg-fill-brand text-text-on-brand">
              <ScissorsIcon size={14} aria-hidden />
            </span>
            Clip to Olli
          </div>
          <div className="mt-3 rounded-md bg-fill-brand-subtle px-3 py-2 text-sm text-text-primary">"A passage you selected on the page."</div>
          <div className="mt-2 rounded-md border border-border-default px-3 py-2 text-sm text-text-tertiary">Why the team should share it</div>
          <figcaption className="mt-2 flex items-center gap-3 text-sm">
            <span className="rounded-md bg-fill-brand px-3 py-1 font-medium text-text-on-brand">Clip to feed</span>
            <span className="text-text-secondary">{isAdmin ? 'Added straight away' : 'Goes to an admin first'}</span>
          </figcaption>
        </figure>
      </section>

      <section aria-labelledby={`${id}-approval`}>
        <SectionTitle id={`${id}-approval`}>Approval</SectionTitle>
        <ul className="mt-3 flex flex-col gap-3">
          {SETTINGS.map((setting) => (
            <li key={setting.key} className="flex items-center gap-3">
              <Checkbox
                id={`${id}-${setting.key}`}
                checked={settings.data?.[setting.key] ?? true}
                disabled={!isAdmin || settings.isLoading || update.isPending}
                onCheckedChange={(checked) => update.mutate({ [setting.key]: checked === true })}
              />
              <label htmlFor={`${id}-${setting.key}`} className="text-sm text-text-primary">
                {setting.label}
              </label>
            </li>
          ))}
        </ul>
        {!isAdmin && <p className="mt-3 text-sm text-text-tertiary">Only admins can change these.</p>}
      </section>
    </div>
  )
}
