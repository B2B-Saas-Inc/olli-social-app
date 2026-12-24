import { useEffect, useState, type ReactNode } from 'react'
import { useQuery } from '@tanstack/react-query'
import { commentCampaignsApi, type CommentCampaign } from '@/api/commentCampaigns'
import { socialAccountsApi } from '@/api/socialAccounts'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { cn } from '@/lib/utils'
import { NETWORK_NAMES } from '@/utils/automations'
import {
  BLANK, checksFollow, conversation, inputOf, parseKeywords, replyExamples, waitsForReply, type Ask, type CampaignInput,
} from '@/utils/commentCampaigns'

const selectClass = 'h-10 w-full rounded-md border border-input bg-surface-raised px-3 text-sm text-text-primary'

function Section({ title, children }: { title: string; children: ReactNode }) {
  return (
    <fieldset className="space-y-4 border-b border-border-default py-6 last:border-b-0">
      <legend className="float-left mb-4 w-full font-semibold text-text-primary">{title}</legend>
      <div className="clear-both space-y-4">{children}</div>
    </fieldset>
  )
}

function Field({ id, label, hint, children }: { id: string; label: string; hint?: ReactNode; children: ReactNode }) {
  return (
    <div className="space-y-1.5">
      <Label htmlFor={id}>{label}</Label>
      {children}
      {hint && <p id={`${id}-hint`} className="text-sm text-text-secondary">{hint}</p>}
    </div>
  )
}

/** One thing people can be asked to do, and whether Olli can see that they did it. */
function Step({ label, checked, disabled, verified, detail, onChange }: {
  label: string; checked: boolean; disabled?: boolean; verified: boolean; detail: string; onChange?: (on: boolean) => void
}) {
  return (
    <label className="grid grid-cols-[auto_1fr_auto] items-start gap-x-3 py-3 text-sm">
      <Checkbox className="mt-0.5" checked={checked} disabled={disabled} onCheckedChange={(on) => onChange?.(on === true)} />
      <span>
        <span className="block text-text-primary">{label}</span>
        <span className="block text-text-secondary">{detail}</span>
      </span>
      <span className={cn('whitespace-nowrap', verified ? 'font-medium text-text-primary' : 'text-text-secondary')}>
        {verified ? 'Checked' : 'Asked only'}
      </span>
    </label>
  )
}

interface Props {
  workspaceId: string
  campaign: CommentCampaign | null
  isAdmin: boolean
  saving: boolean
  onSave: (input: CampaignInput) => void
  onDelete: () => void
}

export function CampaignForm({ workspaceId, campaign, isAdmin, saving, onSave, onDelete }: Props) {
  const saved = JSON.stringify(campaign ? inputOf(campaign) : BLANK)
  const [draft, setDraft] = useState<CampaignInput>(() => JSON.parse(saved))
  const [keywords, setKeywords] = useState(() => draft.keywords.join(', '))
  // Compared as text, so a background refresh does not discard what is being typed.
  useEffect(() => {
    const next: CampaignInput = JSON.parse(saved)
    setDraft(next)
    setKeywords(next.keywords.join(', '))
  }, [saved])
  const set = (changes: Partial<CampaignInput>) => setDraft((current) => ({ ...current, ...changes }))

  const accounts = useQuery({
    queryKey: ['social-accounts', workspaceId], queryFn: () => socialAccountsApi.list(workspaceId), enabled: !!workspaceId,
  })
  const options = (accounts.data?.accounts ?? []).filter((a) => a.destination && ['facebook', 'instagram'].includes(a.platform))
  const account = options.find((a) => a.id === draft.social_account_id)
  const platform = account?.platform ?? (campaign?.social_account_id === draft.social_account_id ? campaign?.platform : null)
  const posts = useQuery({
    queryKey: ['comment-campaign-posts', workspaceId, draft.social_account_id],
    queryFn: () => commentCampaignsApi.posts(workspaceId, draft.social_account_id!),
    enabled: isAdmin && !!account,
    retry: false,
  })
  const choosePost = (id: string) => {
    const post = posts.data?.find((p) => p.id === id)
    set({ post_external_id: id || null, post_title: post?.title ?? null, post_url: post?.url ?? null })
  }
  const keepsPost = draft.post_external_id && !posts.data?.some((p) => p.id === draft.post_external_id)

  const ask = (name: Ask, on: boolean) => setDraft((current) => {
    const others = current.asks.filter((a) => a !== name)
    return { ...current, asks: on ? [...others, name] : others }
  })
  const followChecked = checksFollow(draft, platform)
  const waits = waitsForReply(draft, platform)
  const publicReplies = replyExamples(draft.public_reply)
  const inOrder = (input: CampaignInput) => JSON.stringify({ ...input, asks: [...input.asks].sort() })
  const dirty = !campaign || inOrder(draft) !== inOrder(JSON.parse(saved))

  return (
    <div className="grid items-start gap-x-12 gap-y-8 lg:grid-cols-[minmax(0,1fr)_20rem]">
      <form aria-label={campaign ? `Edit ${campaign.name}` : 'New campaign'} onSubmit={(e) => { e.preventDefault(); onSave(draft) }}>
        <fieldset disabled={!isAdmin} className="min-w-0">
          <div className="flex flex-wrap items-end gap-3 border-b border-border-default pb-6">
            <div className="min-w-[12rem] flex-1">
              <Field id="campaign-name" label="Campaign name">
                <Input id="campaign-name" value={draft.name} maxLength={80} placeholder="Guide giveaway" onChange={(e) => set({ name: e.target.value })} />
              </Field>
            </div>
            {isAdmin && <Button type="submit" disabled={saving || !dirty || !draft.name.trim()}>{saving ? 'Saving…' : 'Save'}</Button>}
          </div>

          <Section title="When someone comments">
            <div className="grid gap-4 xl:grid-cols-2">
              <Field id="campaign-account" label="Account"
                hint={accounts.isSuccess && options.length === 0 ? 'Connect a Facebook Page or Instagram business or creator account in Settings, Integrations.' : undefined}>
                <select id="campaign-account" className={selectClass} value={draft.social_account_id ?? ''}
                  onChange={(e) => set({ social_account_id: e.target.value || null, post_external_id: null, post_title: null, post_url: null })}>
                  <option value="">Choose an account</option>
                  {campaign?.social_account_id && !options.some((a) => a.id === campaign.social_account_id) && (
                    <option value={campaign.social_account_id}>{campaign.account_name}</option>
                  )}
                  {options.map((a) => <option key={a.id} value={a.id}>{NETWORK_NAMES[a.platform]}: {a.name}</option>)}
                </select>
              </Field>
              <Field id="campaign-post" label="Post" hint={posts.isError ? 'Could not load recent posts. You can still use every post.' : undefined}>
                <select id="campaign-post" className={selectClass} value={draft.post_external_id ?? ''} disabled={!draft.social_account_id || !isAdmin}
                  onChange={(e) => choosePost(e.target.value)}>
                  <option value="">Every post</option>
                  {keepsPost && <option value={draft.post_external_id!}>{draft.post_title || 'The chosen post'}</option>}
                  {posts.data?.map((p) => <option key={p.id} value={p.id}>{p.title || 'Post without text'}</option>)}
                </select>
              </Field>
            </div>
            <div className="grid gap-4 xl:grid-cols-2">
              <Field id="campaign-keywords" label="Keywords" hint="Separate several with commas. Capitals don’t matter.">
                <Input id="campaign-keywords" aria-describedby="campaign-keywords-hint" value={keywords} placeholder="Guide"
                  onChange={(e) => { setKeywords(e.target.value); set({ keywords: parseKeywords(e.target.value) }) }} />
              </Field>
              <Field id="campaign-match" label="The comment">
                <select id="campaign-match" className={selectClass} value={draft.match_mode}
                  onChange={(e) => set({ match_mode: e.target.value as CampaignInput['match_mode'] })}>
                  <option value="contains">contains a keyword</option>
                  <option value="exact">is only a keyword</option>
                </select>
              </Field>
            </div>
          </Section>

          <Section title="What you ask them to do">
            <div className="divide-y divide-border-default border-y border-border-default">
              <Step label="Comment the keyword" checked disabled verified detail="This starts the campaign." />
              <Step label="Reply to your DM" checked={waits} disabled={followChecked || !isAdmin} verified
                detail={followChecked ? 'Needed, because Instagram only shares follows after a reply.' : 'The link goes out once they write back.'}
                onChange={(on) => set({ wait_for_reply: on })} />
              <Step label="Follow you" checked={draft.asks.includes('follow')} disabled={!isAdmin} verified={platform !== 'facebook'}
                detail={platform === 'facebook' ? 'Facebook doesn’t tell apps who follows a Page.' : 'Instagram only. People who don’t follow are asked once, then get the link.'}
                onChange={(on) => ask('follow', on)} />
              <Step label="Like the post" checked={draft.asks.includes('like')} disabled={!isAdmin} verified={false}
                detail="Olli can’t check likes for one person." onChange={(on) => ask('like', on)} />
              <Step label="Share the post" checked={draft.asks.includes('share')} disabled={!isAdmin} verified={false}
                detail="Meta doesn’t tell apps who shared." onChange={(on) => ask('share', on)} />
              <Step label="Send it to a friend" checked={draft.asks.includes('send')} disabled={!isAdmin} verified={false}
                detail="Private sends are never visible to apps." onChange={(on) => ask('send', on)} />
            </div>
            <p className="text-sm text-text-secondary">
              Meta’s spam rules don’t allow holding content back until someone likes, shares or follows. Olli asks, and sends the link either way.
            </p>
          </Section>

          <Section title="What you send">
            {waits && (
              <Field id="campaign-opening" label="First message" hint="Ask for a reply here. Meta allows one message until they write back.">
                <Textarea id="campaign-opening" aria-describedby="campaign-opening-hint" rows={2} value={draft.opening_message ?? ''}
                  onChange={(e) => set({ opening_message: e.target.value })} />
              </Field>
            )}
            {followChecked && (
              <Field id="campaign-follow" label="If they don’t follow you yet" hint="Sent once. Their next reply gets the link.">
                <Textarea id="campaign-follow" aria-describedby="campaign-follow-hint" rows={2} value={draft.follow_message ?? ''}
                  onChange={(e) => set({ follow_message: e.target.value })} />
              </Field>
            )}
            <Field id="campaign-message" label="Message with the link">
              <Textarea id="campaign-message" rows={2} value={draft.message ?? ''} onChange={(e) => set({ message: e.target.value })} />
            </Field>
            <Field id="campaign-link" label="Link">
              <Input id="campaign-link" type="url" value={draft.link_url ?? ''} placeholder="https://" onChange={(e) => set({ link_url: e.target.value })} />
            </Field>
            <Field id="campaign-public" label="Public reply to the comment" hint="Optional. Everyone can see it. Put different wordings in braces, like {Sent|Just sent it}, and Olli picks one for each comment.">
              <Textarea id="campaign-public" aria-describedby="campaign-public-hint" rows={3} value={draft.public_reply ?? ''} maxLength={500}
                onChange={(e) => set({ public_reply: e.target.value })} />
            </Field>
          </Section>
        </fieldset>

        {campaign && campaign.problems.length > 0 && (
          <div role="note" className="mt-2 rounded-lg border border-border-default p-4 text-sm">
            <p className="font-medium text-text-primary">Before it can be turned on</p>
            <ul className="mt-1 list-disc pl-5 text-text-secondary">{campaign.problems.map((p) => <li key={p}>{p}</li>)}</ul>
          </div>
        )}
        {isAdmin && campaign && (
          <Button type="button" variant="ghost" className="mt-4 px-0 text-text-secondary hover:text-text-primary" onClick={onDelete}>
            Delete this campaign
          </Button>
        )}
      </form>

      <section aria-labelledby="dm-preview" className="lg:sticky lg:top-6">
        <h2 id="dm-preview" className="font-semibold text-text-primary">What they’ll see</h2>
        <div className="mt-3 space-y-3 rounded-lg bg-fill-ghost-neutral-hover p-4 text-sm">
          <p className="text-text-secondary">They comment “{draft.keywords[0] ?? 'your keyword'}”</p>
          {publicReplies.length === 1 && <p className="text-text-secondary">You reply publicly: “{publicReplies[0]}”</p>}
          {publicReplies.length > 1 && (
            <div className="text-text-secondary">
              <p>You reply publicly with one wording, such as:</p>
              <ul className="mt-1 list-disc pl-5">{publicReplies.map((reply) => <li key={reply}>“{reply}”</li>)}</ul>
            </div>
          )}
          <ol className="space-y-3 border-t border-border-default pt-3">
            {conversation(draft, platform).map((bubble, i) => (
              <li key={i} className={cn('max-w-[85%]', bubble.from === 'them' && 'ml-auto w-fit')}>
                {bubble.note && <p className="mb-1 text-xs text-text-secondary">{bubble.note}</p>}
                <p className={cn('whitespace-pre-wrap break-words rounded-2xl px-3 py-2 text-text-primary',
                  bubble.from === 'them' ? 'bg-fill-brand-subtle' : 'border border-border-default bg-surface-raised')}>
                  <span className="sr-only">{bubble.from === 'them' ? 'They write: ' : 'You send: '}</span>
                  {bubble.text || 'Your message'}
                </p>
              </li>
            ))}
          </ol>
        </div>
      </section>
    </div>
  )
}
