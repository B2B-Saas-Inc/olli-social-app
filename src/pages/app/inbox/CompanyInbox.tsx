import { useEffect, useRef, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { formatDistanceToNowStrict } from 'date-fns'
import { ChevronDown, ExternalLink, Globe, Inbox, Lock, MessageSquare } from 'lucide-react'
import { apiClient } from '@/api/client'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Card } from '@/components/ui/card'
import { Checkbox } from '@/components/ui/checkbox'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Skeleton } from '@/components/ui/skeleton'
import { Switch } from '@/components/ui/switch'
import { Tabs, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { Textarea } from '@/components/ui/textarea'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { EmptyState } from '@/components/shared/EmptyState'
import { PageHeader } from '@/components/shared/PageHeader'
import { NetworkLogo } from '@/components/social/NetworkLogo'
import { networkName } from '@/lib/social'
import { cn, getInitials } from '@/lib/utils'

type State = 'on' | 'delayed' | 'ready' | 'blocked' | 'reconnect' | 'missing'
type Channel = 'all' | 'comments' | 'messages'
interface Box { page_url?: string; platform: string; id?: string; account_id?: string; name?: string; avatar?: string; personal?: boolean; state: State; status: string; notes?: string[]; last_sync_at?: string; configurable?: boolean; x_reconnect?: boolean; reconnect?: boolean; readers?: string[]; responders?: string[] }
interface Member { id: string; name: string }
interface Thread { public_reply?: boolean; title?: string; url?: string; id: string; peer: string; name: string; avatar?: string; preview?: { text: string; outbound: boolean }; mailbox_id: string; unread: boolean; at: string; last_inbound_at?: string; reply_block?: string }
interface Message { id: string; text: string; sender?: string; avatar?: string; direction: string; outcome: string; at: string }
interface Page<T> { data: T[]; next_cursor?: string; conversation?: Thread }

function usePrivateGet<T>(url: string) {
  return useQuery({ queryKey: ['company-inbox', url], queryFn: async ({ signal }) => (await apiClient.get<T>(url, { signal })).data,
    staleTime: 0, gcTime: 0, retry: false, refetchInterval: 30000 })
}

const when = (at: string) => new Date(at).toLocaleString()
const ago = (at: string) => formatDistanceToNowStrict(new Date(at), { addSuffix: true })
const label = (b: Box) => [b.name, networkName(b.platform)].filter(Boolean).join(' · ')
const outcome: Record<string, string> = { confirmed: 'Sent', sending: 'Sending — check conversation', uncertain: 'Check conversation', rejected: 'Rejected' }
// One word for where the account stands; the sentence beside it says what to do.
const stateLabel: Record<State, string> = { on: 'On', delayed: 'Delayed', ready: 'Ready', blocked: 'Needs a step', reconnect: 'Reconnect', missing: 'Not connected' }
const stateTone: Record<State, string> = {
  on: 'bg-status-positive-subtle text-status-positive-text',
  delayed: 'bg-status-warning-subtle text-status-warning-text',
  ready: 'bg-status-info-subtle text-status-info-text',
  blocked: 'bg-status-warning-subtle text-status-warning-text',
  reconnect: 'bg-status-negative-subtle text-status-negative-text',
  missing: 'bg-surface-muted text-text-secondary',
}
const copy = {
  company: {
    title: 'Company inbox',
    description: 'Public comments and private messages on your company accounts. Reply as the account that received them.',
    all: 'All company accounts',
    none: 'No company account is syncing yet. Each account above says what it needs.',
    error: 'Company inbox unavailable. Ask an admin to check your mailbox access.',
  },
  mine: {
    title: 'My inbox',
    description: 'Comments, replies and mentions on your own profiles. Only you can see them.',
    all: 'All my profiles',
    none: 'None of your profiles is syncing yet. Turn one on above.',
    error: 'Your inbox is unavailable. Refresh, then check your workspace access.',
  },
}

/** A person or account: their picture, or initials when the network shares none, with the network in the corner. */
function Face({ name, src, platform, className }: { name?: string; src?: string | null; platform?: string; className?: string }) {
  return <span className={cn('relative inline-flex shrink-0', className)}>
    <Avatar className="h-full w-full">
      {src && <AvatarImage src={src} alt="" referrerPolicy="no-referrer" />}
      <AvatarFallback className="bg-fill-brand-subtle text-xs text-text-secondary">{getInitials(name || '?')}</AvatarFallback>
    </Avatar>
    {platform && <span className="absolute -bottom-0.5 -right-0.5 h-4 w-4 rounded-full bg-surface-raised p-0.5"><NetworkLogo platform={platform} className="h-full w-full" /></span>}
  </span>
}

/** Says, by icon, word and colour, whether a conversation is public or private. */
function ChannelTag({ comment, className }: { comment?: boolean; className?: string }) {
  const Icon = comment ? MessageSquare : Lock
  return <Badge variant="secondary" className={cn('gap-1 border-0 font-medium', comment ? 'bg-status-info-subtle text-status-info-text' : 'bg-fill-selected text-text-primary', className)}>
    <Icon className="h-3 w-3" aria-hidden />{comment ? 'Comment' : 'Message'}
  </Badge>
}

async function authorize(base: string, box: Box) {
  const result = await apiClient.get(base.replace(/\/inbox$/, `/integrations/${box.platform}/authorize`), { params: { mailbox_account_id: box.account_id } })
  window.location.assign(result.data.data.authorize_url)
}

function Grants({ box, base, members, refresh }: { box: Box; base: string; members: Member[]; refresh: () => void }) {
  const [open, setOpen] = useState(box.state === 'ready')
  const [read, setRead] = useState(box.readers ?? [])
  const [write, setWrite] = useState(box.responders ?? [])
  const [confirmed, setConfirmed] = useState(false)
  const [removing, setRemoving] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const url = base + '/mailboxes/' + box.account_id
  const field = 'grant-' + box.account_id
  async function reconnect() {
    setBusy(true)
    try { await authorize(base, box) } catch { setError('Could not start account authorization.'); setBusy(false) }
  }
  async function save(remove = false) {
    setBusy(true); setError('')
    try {
      if (remove) await apiClient.delete(url)
      else await apiClient.put(url, { readers: read, responders: write, confirm_company: confirmed })
      setConfirmed(false); setRemoving(false); refresh()
    } catch { setError('Mailbox settings could not be saved. Refresh and check your access.') }
    finally { setBusy(false) }
  }
  return <div className="mt-3">
    <div className="flex flex-wrap gap-2">
      {(box.x_reconnect || box.reconnect) && <Button size="sm" disabled={busy} onClick={reconnect}>Authorize {networkName(box.platform)} inbox access</Button>}
      <Button size="sm" variant="outline" aria-expanded={open} onClick={() => setOpen(!open)}>Manage access<ChevronDown className={cn('ml-1 h-4 w-4 transition-transform', open && 'rotate-180')} aria-hidden /></Button>
    </div>
    {open && <fieldset disabled={busy} className="mt-3 space-y-3 rounded-md bg-surface-muted p-4">
      <legend className="sr-only">Who can review and reply for {label(box)}</legend>
      <ul className="space-y-2">{members.map(m => <li className="flex flex-wrap items-center gap-x-6 gap-y-1" key={m.id}>
        <span className="min-w-40 text-sm font-medium">{m.name}</span>
        <span className="flex items-center gap-2"><Checkbox id={`${field}-r-${m.id}`} checked={read.includes(m.id)} onCheckedChange={on => {
          setRead(on === true ? [...read, m.id] : read.filter(i => i !== m.id))
          if (on !== true) setWrite(write.filter(i => i !== m.id))
        }} /><Label htmlFor={`${field}-r-${m.id}`}>Review</Label></span>
        <span className="flex items-center gap-2"><Checkbox id={`${field}-w-${m.id}`} checked={write.includes(m.id)} disabled={!read.includes(m.id)}
          onCheckedChange={on => setWrite(on === true ? [...write, m.id] : write.filter(i => i !== m.id))} /><Label htmlFor={`${field}-w-${m.id}`}>Reply</Label></span>
      </li>)}</ul>
      <div className="flex items-center gap-2"><Checkbox id={field + '-confirm'} checked={confirmed} onCheckedChange={on => setConfirmed(on === true)} />
        <Label htmlFor={field + '-confirm'}>I confirm {box.name} is a company-owned account.</Label></div>
      <div className="flex flex-wrap gap-2">
        <Button size="sm" disabled={!box.configurable || !confirmed || !read.length} onClick={() => save()}>Save access</Button>
        {box.id && <Button size="sm" variant="outline" onClick={() => setRemoving(true)}>Disconnect mailbox</Button>}
      </div>
    </fieldset>}
    {error && <p role="alert" className="mt-2 text-sm text-status-negative-text">{error}</p>}
    <ConfirmDialog open={removing} onOpenChange={setRemoving} title="Disconnect this mailbox?" description={`Olli stops syncing ${label(box)} and deletes its stored messages and comments. Nothing changes on ${networkName(box.platform)}.`}
      confirmLabel="Disconnect" loading={busy} onConfirm={() => save(true)} />
  </div>
}

// A member's own profile has one switch: on for them, or off.
function OwnSwitch({ box, base, refresh }: { box: Box; base: string; refresh: () => void }) {
  const [busy, setBusy] = useState(false)
  const [removing, setRemoving] = useState(false)
  const [error, setError] = useState('')
  const url = base + '/mailboxes/' + box.account_id
  async function run(action: () => Promise<unknown>, failure: string) {
    setBusy(true); setError('')
    try { await action(); setRemoving(false); refresh() } catch { setError(failure) } finally { setBusy(false) }
  }
  return <div className="mt-3 flex flex-wrap items-center gap-2">
    {box.reconnect && <Button size="sm" disabled={busy} onClick={() => run(() => authorize(base, box), 'Could not start account authorization.')}>Authorize {networkName(box.platform)} inbox access</Button>}
    {!box.id && box.configurable && <Button size="sm" disabled={busy} onClick={() => run(() => apiClient.put(url, {}), 'Could not turn this inbox on. Refresh and try again.')}>Turn on</Button>}
    {box.id && <Button size="sm" variant="outline" disabled={busy} onClick={() => setRemoving(true)}>Turn off</Button>}
    {error && <p role="alert" className="text-sm text-status-negative-text">{error}</p>}
    <ConfirmDialog open={removing} onOpenChange={setRemoving} title="Turn this inbox off?" description={`Olli stops syncing ${label(box)} and deletes its stored comments and messages. Nothing changes on ${networkName(box.platform)}.`}
      confirmLabel="Turn off" loading={busy} onConfirm={() => run(() => apiClient.delete(url), 'Could not turn this inbox off. Refresh and try again.')} />
  </div>
}

function Accounts({ boxes, mine, admin, members, base, activeCount, refresh }: { boxes: Box[]; mine: boolean; admin: boolean; members: Member[]; base: string; activeCount: number; refresh: () => void }) {
  const [open, setOpen] = useState(activeCount === 0)
  return <Card>
    <button type="button" className="flex w-full items-center justify-between gap-3 rounded-lg p-4 text-left focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring" aria-expanded={open} onClick={() => setOpen(!open)}>
      <span><span className="font-semibold text-text-primary">Accounts</span>
        <span className="ml-2 text-sm text-text-secondary">{activeCount ? `${activeCount} of ${boxes.length} syncing` : 'None syncing yet'}</span></span>
      <ChevronDown className={cn('h-4 w-4 text-text-secondary transition-transform', open && 'rotate-180')} aria-hidden />
    </button>
    {open && <div className="border-t border-border px-4">
      <ul className="divide-y divide-border">{boxes.map(b => <li className="flex gap-3 py-4" key={b.account_id ?? b.platform}>
        {b.name ? <Face name={b.name} src={b.avatar} platform={b.platform} className="mt-0.5 h-10 w-10" />
          : <span className="mt-0.5 flex h-10 w-10 shrink-0 items-center justify-center rounded-full bg-surface-muted"><NetworkLogo platform={b.platform} className="h-5 w-5" /></span>}
        <div className="min-w-0 flex-1">
          <div className="flex flex-wrap items-center gap-2"><span className="font-medium text-text-primary">{b.name ?? networkName(b.platform)}</span>
            {b.name && <span className="text-sm text-text-secondary">{networkName(b.platform)}</span>}
            <Badge variant="secondary" className={cn('border-0', stateTone[b.state])}>{stateLabel[b.state] ?? b.status}</Badge></div>
          <p className="mt-1 text-sm text-text-primary">{b.status}{b.last_sync_at && <span className="text-text-secondary"> · Synced {ago(b.last_sync_at)}</span>}</p>
          {b.notes?.map(note => <p className="text-sm text-text-secondary" key={note}>{note}</p>)}
          {b.page_url && <p className="text-sm text-text-secondary"><a href={b.page_url} target="_blank" rel="noopener noreferrer" className="inline-flex items-center gap-1 underline">Open the LinkedIn Page<ExternalLink className="h-3 w-3" aria-hidden /></a> and select Inbox in admin view to read its messages.</p>}
          {mine ? <OwnSwitch box={b} base={base} refresh={refresh} />
            : (b.configurable || b.reconnect || b.x_reconnect || (b.id && admin)) && <Grants key={JSON.stringify([b.readers, b.responders])} box={b} base={base} members={members} refresh={refresh} />}
        </div>
      </li>)}</ul>
      {mine && !boxes.length && <p className="py-4 text-sm">None of your connected profiles has an inbox Olli can read. Connect Bluesky, Threads, YouTube or an Instagram creator account under your own name in Settings &gt; Integrations.</p>}
      {mine && <p className="border-t border-border py-3 text-sm text-text-secondary">Facebook profiles, private Instagram accounts and LinkedIn member messages are closed to every app, so they cannot appear here.</p>}
    </div>}
  </Card>
}

export function CompanyInbox({ workspaceId, scope = 'company' }: { workspaceId: string; scope?: 'company' | 'mine' }) {
  const base = '/workspaces/' + workspaceId + '/inbox'
  const mine = scope === 'mine'
  const text = copy[scope]
  const boxes = usePrivateGet<{ data: Box[]; members: Member[]; admin: boolean }>(base + '/mailboxes' + (mine ? '?scope=mine' : ''))
  const [filter, setFilter] = useState('all')
  const [channel, setChannel] = useState<Channel>('all')
  const [unread, setUnread] = useState(false)
  if (boxes.isError) return <EmptyState icon={Inbox} title={text.title} description={text.error} />
  if (!boxes.data) return <div className="space-y-4" role="status" aria-label="Loading accounts"><Skeleton className="h-10 w-64" /><Skeleton className="h-14 w-full" /><Skeleton className="h-72 w-full" /></div>
  const { admin, members } = boxes.data
  const active = boxes.data.data.filter(b => b.id && (b.state === 'on' || b.state === 'delayed'))
  return <section className="ph-no-capture ph-ignore space-y-4" data-ph-no-capture data-private-inbox>
    <PageHeader title={text.title} description={text.description} className="mb-4" />
    <Accounts key={active.length ? 'some' : 'none'} boxes={boxes.data.data} mine={mine} admin={admin} members={members} base={base} activeCount={active.length} refresh={() => boxes.refetch()} />
    {active.length > 0 ? <>
      <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
        <Tabs value={channel} onValueChange={value => setChannel(value as Channel)}><TabsList aria-label="Show">
          <TabsTrigger value="all">All</TabsTrigger>
          <TabsTrigger value="comments" className="gap-1.5"><MessageSquare className="h-3.5 w-3.5" aria-hidden />Comments</TabsTrigger>
          <TabsTrigger value="messages" className="gap-1.5"><Lock className="h-3.5 w-3.5" aria-hidden />Messages</TabsTrigger>
        </TabsList></Tabs>
        <Select value={filter} onValueChange={setFilter}><SelectTrigger className="w-64" aria-label="Account"><SelectValue /></SelectTrigger>
          <SelectContent><SelectItem value="all">{text.all}</SelectItem>
            {active.map(b => <SelectItem key={b.id} value={b.id!}><span className="inline-flex items-center gap-2"><NetworkLogo platform={b.platform} />{b.name}</span></SelectItem>)}</SelectContent></Select>
        <span className="flex items-center gap-2"><Switch id={'unread-' + scope} checked={unread} onCheckedChange={setUnread} /><Label htmlFor={'unread-' + scope}>Unread only</Label></span>
      </div>
      <Threads key={filter + channel + unread} boxes={active} base={base} scope={scope} filter={filter === 'all' ? '' : filter} channel={channel} unread={unread} />
      <p className="text-sm text-text-secondary">The past seven days. Comments come from each account's 25 most recent posts. Group chats and message requests are not included.</p>
    </> : <p role="status" className="text-sm text-text-secondary">{text.none}</p>}
  </section>
}

function Threads({ boxes, base, scope, filter, channel, unread }: { boxes: Box[]; base: string; scope: string; filter: string; channel: Channel; unread: boolean }) {
  const [cursor, setCursor] = useState('')
  const [selected, setSelected] = useState<Thread | null>(null)
  const query = new URLSearchParams({ scope, mailbox_id: filter, kind: channel === 'all' ? '' : channel, unread: String(unread), before: cursor })
  const result = usePrivateGet<Page<Thread>>(base + '/conversations?' + query)
  const box = boxes.find(b => b.id === selected?.mailbox_id)
  const rows = result.data?.data ?? []
  const synced = boxes.filter(b => !filter || b.id === filter).every(b => b.state === 'on' && b.last_sync_at)
  const nothing = unread ? 'Nothing unread.' : !synced ? 'Nothing yet. The first sync is still running or delayed.'
    : channel === 'messages' ? 'No private messages in the past seven days.' : channel === 'comments' ? 'No comments in the past seven days.' : 'No comments or messages in the past seven days.'
  return <Card className="grid grid-cols-1 overflow-hidden md:h-[36rem] md:grid-cols-[20rem_minmax(0,1fr)]">
    <div className="flex min-h-0 min-w-0 flex-col border-b border-border md:border-b-0 md:border-r">
      <h2 className="sr-only">Conversations</h2>
      <div className="min-h-0 flex-1 space-y-0.5 overflow-y-auto p-1.5">
        {result.isError ? <p role="status" className="p-3 text-sm">Conversation list unavailable.</p>
          : !result.data ? <div className="space-y-2 p-2" role="status" aria-label="Loading conversations">{[0, 1, 2].map(i => <Skeleton key={i} className="h-16 w-full" />)}</div>
          : rows.map(t => {
            const from = boxes.find(b => b.id === t.mailbox_id)
            return <button type="button" key={t.id} aria-current={selected?.id === t.id} onClick={() => setSelected(t)}
              className={cn('flex w-full gap-3 rounded-md p-2.5 text-left transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring', 'border-l-[3px]', selected?.id === t.id ? 'border-primary bg-surface-muted' : 'border-transparent hover:bg-surface-muted')}>
              <Face name={t.name} src={t.avatar} platform={from?.platform} className="mt-0.5 h-10 w-10" />
              <span className="min-w-0 flex-1">
                <span className="flex items-baseline justify-between gap-2">
                  <span className={cn('truncate text-sm text-text-primary', t.unread ? 'font-semibold' : 'font-medium')}>{t.name}</span>
                  <time className="shrink-0 text-xs text-text-secondary" dateTime={t.at} title={when(t.at)}>{ago(t.at).replace(' ago', '')}</time>
                </span>
                <span className={cn('block truncate text-sm', t.unread ? 'text-text-primary' : 'text-text-secondary')}>{t.preview?.outbound && 'You: '}{t.preview?.text}</span>
                <span className="mt-1 flex items-center gap-2"><ChannelTag comment={t.public_reply} />
                  {t.title && <span className="truncate text-xs text-text-secondary">on “{t.title}”</span>}</span>
              </span>
              {t.unread && <span className="mt-2 h-2 w-2 shrink-0 rounded-full bg-primary"><span className="sr-only">Unread</span></span>}
            </button>
          })}
        {result.data && !rows.length && <p className="p-3 text-sm text-text-secondary">{nothing}</p>}
      </div>
      {(result.data?.next_cursor || cursor) && <div className="flex gap-2 border-t border-border p-2">
        {cursor && <Button size="sm" variant="outline" onClick={() => setCursor('')}>Newest</Button>}
        {result.data?.next_cursor && <Button size="sm" variant="outline" onClick={() => setCursor(result.data!.next_cursor!)}>Older</Button>}
      </div>}
    </div>
    {selected && box ? <History key={selected.id} url={base + '/conversations/' + selected.id} box={box} markRead={() => result.refetch()} />
      : <div className="flex items-center justify-center p-8"><div className="text-center"><Inbox className="mx-auto mb-3 h-10 w-10 text-text-secondary" aria-hidden />
        <p className="text-sm font-medium text-text-primary">Select a conversation</p><p className="mt-1 text-xs text-text-secondary">Comments are public. Messages are private.</p></div></div>}
  </Card>
}

function History({ url, box, markRead }: { url: string; box: Box; markRead: () => void }) {
  const [cursor, setCursor] = useState('')
  const result = usePrivateGet<Page<Message>>(url + '/messages?before=' + encodeURIComponent(cursor))
  const thread = !result.isError && result.data?.conversation
  const seen = thread && thread.unread && thread.last_inbound_at
  const [draft, setDraft] = useState('')
  const [notice, setNotice] = useState('')
  const pending = useRef(false)
  const [busy, setBusy] = useState(false)
  const key = useRef('')
  const refreshRead = useRef(markRead)
  refreshRead.current = markRead
  useEffect(() => {
    if (seen && !cursor) apiClient.patch(url + '/read', { seen_through: seen }).then(() => refreshRead.current()).catch(() => {})
  }, [url, seen, cursor])
  async function send() {
    if (!thread || thread.reply_block || !draft.trim() || pending.current) return
    pending.current = true; setBusy(true)
    key.current ||= crypto.randomUUID()
    setNotice('Sending…')
    try {
      const { data } = await apiClient.post(url + '/replies', { text: draft, request_id: key.current })
      const state = data.data.outcome
      setNotice(outcome[state] ?? 'Check conversation')
      if (state === 'confirmed') { setDraft(''); key.current = '' }
      if (state === 'rejected') key.current = ''
    } catch { setNotice('Reply not confirmed. Check the conversation before trying again.') }
    finally { await result.refetch(); pending.current = false; setBusy(false) }
  }
  if (!thread || !result.data) return <div className="p-4" role="status">{result.isError ? 'Message history unavailable.' : <Skeleton className="h-40 w-full" />}</div>
  const comment = !!thread.public_reply
  const limit = comment && box.platform === 'bluesky' ? 300 : box.platform === 'threads' ? 500 : 1000
  const messages = [...result.data.data].reverse()
  return <section className="flex min-h-0 min-w-0 flex-col" aria-label={(comment ? 'Comment from ' : 'Messages with ') + thread.name}>
    <header className="flex items-center gap-3 border-b border-border p-4">
      <Face name={thread.name} src={thread.avatar} platform={box.platform} className="h-10 w-10" />
      <div className="min-w-0 flex-1"><h2 className="truncate font-semibold text-text-primary">{thread.name}</h2>
        <p className="truncate text-sm text-text-secondary">{comment ? 'Commented on a post by' : 'Private messages with'} {box.name}</p></div>
      <ChannelTag comment={comment} />
    </header>
    <div className={cn('min-h-0 flex-1 overflow-y-auto p-4', comment ? 'space-y-4' : 'space-y-3')}>
      {result.data.next_cursor && <Button size="sm" variant="outline" onClick={() => setCursor(result.data!.next_cursor!)}>Older</Button>}
      {comment && (thread.title || thread.url) && <div className="rounded-md border border-border bg-surface-muted p-3">
        <p className="flex items-center gap-2 text-xs font-medium text-text-secondary"><Face name={box.name} src={box.avatar} className="h-5 w-5" />{box.name}’s post</p>
        {thread.title && <p className="mt-1.5 text-sm text-text-primary">{thread.title}</p>}
        {thread.url && <a href={thread.url} target="_blank" rel="noopener noreferrer" className="mt-1.5 inline-flex items-center gap-1 text-xs text-primary underline">View post<ExternalLink className="h-3 w-3" aria-hidden /></a>}
      </div>}
      {messages.map((m, index) => {
        const own = m.direction === 'outbound'
        const who = own ? box.name : m.sender || thread.name
        const sent = own && outcome[m.outcome]
        // A comment thread reads top-down like the post it sits under; a private chat reads as two sides.
        if (comment) return <div key={m.id} className={cn('flex gap-3', index > 0 && 'ml-6 border-l-2 border-border pl-4')}>
          <Face name={who} src={own ? box.avatar : m.avatar} className="h-8 w-8" />
          <div className="min-w-0"><p className="text-sm"><span className="font-medium text-text-primary">{who}</span>
            <time className="ml-2 text-xs text-text-secondary" dateTime={m.at} title={when(m.at)}>{ago(m.at)}</time>{sent && <span className="ml-2 text-xs text-text-secondary">{sent}</span>}</p>
            <p className="whitespace-pre-wrap break-words text-sm text-text-primary">{m.text}</p></div>
        </div>
        return <div key={m.id} className={cn('flex items-start gap-2', own && 'flex-row-reverse')}>
          {!own && <Face name={who} src={m.avatar || thread.avatar} className="h-7 w-7" />}
          <div className={cn('max-w-[75%]', own && 'text-right')}>
            <p className={cn('inline-block whitespace-pre-wrap break-words rounded-lg px-3 py-2 text-left text-sm', own ? 'bg-primary text-primary-foreground' : 'bg-surface-muted text-text-primary')}>{m.text}</p>
            <p className="mt-0.5 text-xs text-text-secondary"><time dateTime={m.at} title={when(m.at)}>{ago(m.at)}</time>{sent && ' · ' + sent}</p>
          </div>
        </div>
      })}
    </div>
    <footer className="space-y-2 border-t border-border p-4">
      {cursor ? <Button size="sm" onClick={() => setCursor('')}>Return to latest</Button> : thread.reply_block ? <p className="text-sm text-text-secondary">{thread.reply_block}</p> : <>
        <Label htmlFor={'reply-' + thread.id} className="flex items-center gap-1.5 text-text-secondary">
          {comment ? <Globe className="h-3.5 w-3.5 shrink-0" aria-hidden /> : <Lock className="h-3.5 w-3.5 shrink-0" aria-hidden />}
          {comment ? `Public reply as ${box.name}. Anyone who sees the post can read it.` : `Private message as ${box.name}. Only ${thread.name} sees it.`}</Label>
        <Textarea id={'reply-' + thread.id} rows={2} maxLength={limit} value={draft} disabled={busy} placeholder={comment ? 'Reply to this comment' : 'Write a message'}
          onChange={e => { setDraft(e.target.value); key.current = ''; setNotice('') }} />
        <div className="flex items-center justify-between gap-3">
          <span className="text-xs text-text-secondary">{draft.length}/{limit}</span>
          <Button disabled={!draft.trim() || busy} onClick={send}>{comment ? 'Post public reply' : 'Send private message'}</Button>
        </div>
      </>}
      <p role="status" className="text-sm text-text-secondary">{notice}</p>
    </footer>
  </section>
}
