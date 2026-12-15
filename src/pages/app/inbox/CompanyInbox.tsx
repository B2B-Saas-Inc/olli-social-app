import { useEffect, useRef, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { apiClient } from '@/api/client'
import { Button } from '@/components/ui/button'
import { PageHeader } from '@/components/shared/PageHeader'

interface Box { page_url?: string; platform: string; id?: string; account_id?: string; name?: string; status: string; last_sync_at?: string; configurable?: boolean; x_reconnect?: boolean; reconnect?: boolean; readers?: string[]; responders?: string[] }
interface Member { id: string; name: string }
interface Thread { public_reply?: boolean; id: string; peer: string; mailbox_id: string; unread: boolean; at: string; last_inbound_at?: string; reply_block?: string }
interface Message { id: string; text: string; direction: string; outcome: string; at: string }
interface Page<T> { data: T[]; next_cursor?: string; conversation?: Thread }

function usePrivateGet<T>(url: string) {
  return useQuery({ queryKey: ['company-inbox', url], queryFn: async ({ signal }) => (await apiClient.get<T>(url, { signal })).data,
    staleTime: 0, gcTime: 0, retry: false, refetchInterval: 30000 })
}

const when = (at: string) => new Date(at).toLocaleString()
const platform = (value: string) => value === 'twitter' ? 'X' : value === 'youtube' ? 'YouTube' : value === 'linkedin' ? 'LinkedIn' : value.charAt(0).toUpperCase() + value.slice(1)
const label = (b: Box) => [b.name, platform(b.platform)].filter(Boolean).join(' · ')
const outcome: Record<string, string> = { confirmed: 'Sent', sending: 'Sending — check conversation', uncertain: 'Check conversation', rejected: 'Rejected' }

function Grants({ box, base, members, refresh }: { box: Box; base: string; members: Member[]; refresh: () => void }) {
  const [read, setRead] = useState(box.readers ?? [])
  const [write, setWrite] = useState(box.responders ?? [])
  const [confirmed, setConfirmed] = useState(false)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState('')
  const url = base + '/mailboxes/' + box.account_id
  async function reconnect() {
    setBusy(true)
    try {
      const result = await apiClient.get(base.replace(/\/inbox$/, `/integrations/${box.platform}/authorize`), { params: { mailbox_account_id: box.account_id } })
      window.location.assign(result.data.data.authorize_url)
    } catch { setError('Could not start account authorization.'); setBusy(false) }
  }
  async function save(remove = false) {
    setBusy(true); setError('')
    try {
      if (remove) await apiClient.delete(url)
      else await apiClient.put(url, { readers: read, responders: write, confirm_company: confirmed })
      setConfirmed(false); refresh()
    } catch { setError('Mailbox settings could not be saved. Refresh and check your access.') }
    finally { setBusy(false) }
  }
  return <details className="mt-2"><summary>Manage mailbox access</summary>
    <fieldset disabled={busy} className="space-y-2 py-2">
      {(box.x_reconnect || box.reconnect) && <Button onClick={reconnect}>Authorize {platform(box.platform)} inbox access</Button>}
      {members.map(m => <div className="flex flex-wrap gap-3" key={m.id}><strong>{m.name}</strong>
        <label><input type="checkbox" checked={read.includes(m.id)} onChange={e => {
          setRead(e.target.checked ? [...read, m.id] : read.filter(i => i !== m.id))
          if (!e.target.checked) setWrite(write.filter(i => i !== m.id))
        }} /> Review</label>
        <label><input type="checkbox" checked={write.includes(m.id)} disabled={!read.includes(m.id)} onChange={e => setWrite(e.target.checked ? [...write, m.id] : write.filter(i => i !== m.id))} /> Reply</label>
      </div>)}
      <label className="block"><input type="checkbox" checked={confirmed} onChange={e => setConfirmed(e.target.checked)} /> I confirm {box.name} is a company-owned account.</label>
      <Button disabled={!box.configurable || !confirmed || !read.length} onClick={() => save()}>Save access</Button>{' '}
      {box.id && <Button variant="outline" onClick={() => { if (window.confirm('Disconnect this mailbox and delete its stored messages?')) save(true) }}>Disconnect mailbox</Button>}
    </fieldset>{error && <p role="alert">{error}</p>}
  </details>
}

export function CompanyInbox({ workspaceId }: { workspaceId: string }) {
  const base = '/workspaces/' + workspaceId + '/inbox'
  const boxes = usePrivateGet<{ data: Box[]; members: Member[]; admin: boolean }>(base + '/mailboxes')
  const [filter, setFilter] = useState('')
  const [unread, setUnread] = useState(false)
  if (!boxes.data || boxes.isError) return <p role="status">{boxes.isError ? 'Company inbox unavailable. Ask an admin to check your mailbox access.' : 'Loading company accounts…'}</p>
  const { admin, members } = boxes.data
  const active = boxes.data.data.filter(b => b.id && ['Receiving', 'Initial sync pending', 'Sync delayed'].includes(b.status))
  return <section className="ph-no-capture ph-ignore space-y-4" data-ph-no-capture data-private-inbox>
    <PageHeader title="Company inbox" description="Review private messages, public comments and mentions. Reply as the company account that received them." />
    <details><summary>Accounts and sync status</summary><ul className="divide-y">{boxes.data.data.map(b =>
      <li className="py-2" key={b.account_id ?? b.platform}><strong>{label(b)}</strong> — {b.status}{b.last_sync_at && ' · Last synced ' + when(b.last_sync_at)}
        {b.page_url && <p><a href={b.page_url} target="_blank" rel="noopener noreferrer" className="underline">Open LinkedIn Page</a> and select Inbox in admin view.</p>}
        {(b.configurable || b.reconnect || b.x_reconnect || (b.id && admin)) && <Grants key={JSON.stringify([b.readers,b.responders])} box={b} base={base} members={members} refresh={() => boxes.refetch()} />}
      </li>)}</ul></details>
    <div className="flex flex-wrap items-center gap-4"><label>Mailbox <select value={filter} onChange={e => setFilter(e.target.value)}>
      <option value="">All company accounts</option>{active.map(b => <option key={b.id} value={b.id}>{label(b)}</option>)}</select></label>
      <label><input type="checkbox" checked={unread} onChange={e => setUnread(e.target.checked)} /> Unread only</label></div>
    <p className="text-sm text-muted-foreground">One-to-one conversations from the past seven days. Group chats and requests requiring acceptance are not supported.</p>
    {active.length > 0 && <Threads key={filter + unread} boxes={active} base={base} filter={filter} unread={unread} />}
  </section>
}

function Threads({ boxes, base, filter, unread }: { boxes: Box[]; base: string; filter: string; unread: boolean }) {
  const [cursor, setCursor] = useState('')
  const [selected, setSelected] = useState<Thread | null>(null)
  const result = usePrivateGet<Page<Thread>>(base + '/conversations?' + new URLSearchParams({ mailbox_id: filter, unread: String(unread), before: cursor }))
  const box = boxes.find(b => b.id === selected?.mailbox_id)
  if (!result.data || result.isError) return <p role="status">{result.isError ? 'Conversation list unavailable.' : 'Loading conversations…'}</p>
  return <div className="grid gap-4 md:grid-cols-[minmax(14rem,1fr)_2fr]">
    <div className="space-y-2"><h2 className="font-semibold">Conversations</h2>
      {result.data.data.map(t => <button className="block rounded border p-2 text-left w-full" key={t.id} onClick={() => setSelected(t)}>
        {t.unread && <b>Unread · </b>}{t.public_reply ? 'Public · ' : 'Private · '}{t.peer}<small className="block">{boxes.find(b => b.id === t.mailbox_id)?.name} · {when(t.at)}</small></button>)}
      {!result.data.data.length && <p>{unread ? 'No unread conversations.' : boxes.filter(b => !filter || b.id === filter).every(b => b.status === 'Receiving') ? 'No messages in this period.' : 'No messages available. Check the account sync status.'}</p>}
      {result.data.next_cursor && <Button variant="outline" onClick={() => setCursor(result.data!.next_cursor!)}>Older conversations</Button>}
      {cursor && <Button variant="outline" onClick={() => setCursor('')}>Newest conversations</Button>}
    </div>
    {selected && box ? <History key={selected.id} url={base + '/conversations/' + selected.id} box={box} markRead={() => result.refetch()} /> : <p>Select a conversation to review its messages.</p>}
  </div>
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
  if (!thread || !result.data) return <p role="status">{result.isError ? 'Message history unavailable.' : 'Loading history…'}</p>
  return <section className="space-y-3"><h2 className="font-semibold">Conversation with {thread.peer}</h2>
    <p>{label(box)} · <strong>{thread.public_reply ? 'Public conversation' : 'Private message'}</strong></p>
    {result.data.next_cursor && <Button variant="outline" onClick={() => setCursor(result.data!.next_cursor!)}>Older messages</Button>}
    {[...result.data.data].reverse().map(m => <div key={m.id} className="border-l-2 pl-3">
      <small>{m.direction === 'inbound' ? thread.peer : box.name} · {when(m.at)} {m.direction === 'outbound' && outcome[m.outcome]}</small>
      <p className="whitespace-pre-wrap break-words">{m.text}</p></div>)}
    {cursor ? <Button onClick={() => setCursor('')}>Return to latest messages</Button> : thread.reply_block ? <p>{thread.reply_block}</p> : <>
      <label className="block">Reply as {label(box)} to {thread.peer}
        <textarea className="block w-full border rounded p-2" maxLength={box.platform === 'threads' ? 500 : 1000} value={draft} disabled={busy} onChange={e => { setDraft(e.target.value); key.current = ''; setNotice('') }} /></label>
      <Button disabled={!draft.trim() || busy} onClick={send}>{thread.public_reply ? 'Post public reply' : 'Send private reply'}</Button>
    </>}
    <p role="status">{notice}</p>
  </section>
}
