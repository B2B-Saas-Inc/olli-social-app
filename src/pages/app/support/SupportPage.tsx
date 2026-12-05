import { useState, useEffect, useRef, useCallback } from 'react'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import toast from 'react-hot-toast'
import { HelpCircle, Send, Plus, ArrowLeft, Loader2, MessageSquare, Clock } from 'lucide-react'
import { posthog } from '@/lib/posthog'
import { supportIdentity } from '@/lib/supportSignIn'
import {
  claimSupportSession,
  isFromCustomer,
  isRateLimited,
  loadThread,
  newTicketMessage,
  statusLabel,
  ticketPreview,
  type Message,
  type Ticket,
} from '@/lib/support'
import { useAuthStore } from '@/stores/authStore'
import { PageHeader } from '@/components/shared/PageHeader'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { Badge } from '@/components/ui/badge'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { cn } from '@/lib/utils'

const newTicketSchema = z.object({
  subject: z.string().min(3, 'Subject is required'),
  description: z.string().min(10, 'Please describe your issue in more detail'),
})

type NewTicketForm = z.infer<typeof newTicketSchema>

type View = 'list' | 'new' | 'thread'

export default function SupportPage() {
  const { user } = useAuthStore()
  const [view, setView] = useState<View>('list')
  const [tickets, setTickets] = useState<Ticket[]>([])
  const [activeTicketId, setActiveTicketId] = useState<string | null>(null)
  const [messages, setMessages] = useState<Message[]>([])
  const [reply, setReply] = useState('')
  const [sending, setSending] = useState(false)
  const [loading, setLoading] = useState(true)
  const [available, setAvailable] = useState(false)
  const [listFailed, setListFailed] = useState(false)
  const [threadState, setThreadState] = useState<'loading' | 'ready' | 'failed'>('loading')
  const [category, setCategory] = useState('general')
  const messagesEndRef = useRef<HTMLDivElement>(null)

  const { register, handleSubmit, formState: { errors }, reset } = useForm<NewTicketForm>({
    resolver: zodResolver(newTicketSchema),
  })

  const loadTickets = useCallback(async () => {
    try {
      const res = await posthog.conversations.getTickets({ limit: 50 })
      if (!res) throw new Error('Support is not available')
      setTickets(res.results)
      setListFailed(false)
    } catch (err) {
      console.warn('[Support] Failed to load tickets:', err)
      setListFailed(true)
    } finally {
      setLoading(false)
    }
  }, [])

  // Wait for Conversations API
  useEffect(() => {
    if (!user?.id) return
    let closed = false
    let timeout: ReturnType<typeof setTimeout> | undefined

    const start = async () => {
      // Settled before the first request, which goes by the identity set then
      const verified = await supportIdentity.verify(user.id)
      if (closed) return
      if (!verified && claimSupportSession(user.id, localStorage)) {
        // Someone else used support in this browser. Start a new session; the
        // SDK only sets one up again on a fresh page load.
        posthog.conversations.reset()
        window.location.reload()
        return
      }
      setAvailable(true)
      loadTickets()
    }

    const check = setInterval(() => {
      if (!posthog.conversations?.isAvailable?.()) return
      clearInterval(check)
      clearTimeout(timeout)
      start()
    }, 500)
    timeout = setTimeout(() => { clearInterval(check); setLoading(false) }, 10000)
    return () => { closed = true; clearInterval(check); clearTimeout(timeout) }
  }, [user?.id, loadTickets])

  const openThread = useCallback((ticketId: string) => {
    setMessages([])
    setReply('')
    setThreadState('loading')
    setActiveTicketId(ticketId)
    setView('thread')
  }, [])

  // Load the open thread, then poll it for new messages
  useEffect(() => {
    if (view !== 'thread' || !activeTicketId) return
    let closed = false
    let timer: ReturnType<typeof setTimeout> | undefined

    const refresh = async () => {
      try {
        const thread = await loadThread((after) => posthog.conversations.getMessages(activeTicketId, after))
        if (closed) return
        setMessages(thread.messages)
        setThreadState('ready')
        if (thread.unread > 0) await posthog.conversations.markAsRead(activeTicketId)
      } catch (err) {
        console.warn('[Support] Failed to load messages:', err)
        // A missed poll leaves the messages already shown
        if (!closed) setThreadState((state) => (state === 'ready' ? state : 'failed'))
      }
      if (!closed) timer = setTimeout(refresh, 5000)
    }

    refresh()
    return () => { closed = true; clearTimeout(timer) }
  }, [view, activeTicketId])

  // Scroll to the bottom when a message arrives, not on every poll
  const lastMessageId = messages[messages.length - 1]?.id
  useEffect(() => {
    messagesEndRef.current?.scrollIntoView({ behavior: 'smooth', block: 'nearest' })
  }, [lastMessageId])

  const submitNewTicket = async (data: NewTicketForm) => {
    setSending(true)
    try {
      const res = await posthog.conversations.sendMessage(
        newTicketMessage(category, data.subject, data.description),
        { name: user?.display_name || undefined, email: user?.email || undefined },
        true
      )
      // Null means nothing was sent, so the form keeps what was typed
      if (!res) throw new Error('Support is not available')
      posthog?.capture?.('support_ticket_submitted', { subject: data.subject, category })
      reset()
      setCategory('general')
      toast.success('Ticket submitted')
      openThread(res.ticket_id)
      loadTickets()
    } catch (err) {
      console.error('[Support] sendMessage failed:', err)
      toast.error(isRateLimited(err)
        ? 'Too many requests. Wait a minute, then try again.'
        : 'Failed to submit ticket. Please try again.')
    } finally {
      setSending(false)
    }
  }

  const sendReply = async () => {
    if (!reply.trim() || !activeTicketId) return
    setSending(true)
    try {
      const content = reply.trim()
      const res = await posthog.conversations.sendMessage(content)
      if (!res) throw new Error('Support is not available')
      // Shown at once; the next poll brings the stored copy, under the same ID
      setMessages((prev) => prev.some((m) => m.id === res.message_id) ? prev : [...prev, {
        id: res.message_id,
        content,
        author_type: 'customer',
        created_at: res.created_at,
        is_private: false,
      }])
      setReply('')
    } catch (err) {
      toast.error(isRateLimited(err) ? 'Too many requests. Wait a minute, then try again.' : 'Failed to send reply')
    } finally {
      setSending(false)
    }
  }

  if (loading) {
    return (
      <div>
        <PageHeader title="Support" icon={HelpCircle} />
        <div className="flex items-center justify-center h-40">
          <Loader2 className="h-6 w-6 animate-spin text-muted-foreground" />
        </div>
      </div>
    )
  }

  if (!available) {
    return (
      <div>
        <PageHeader title="Support" icon={HelpCircle} />
        <Card className="max-w-lg">
          <CardContent className="py-8 text-center">
            <p className="text-muted-foreground">Support is temporarily unavailable. Please email us at <a href="mailto:support@ollisocial.com" className="text-primary hover:underline">support@ollisocial.com</a>.</p>
          </CardContent>
        </Card>
      </div>
    )
  }

  // ── New Ticket Form ──
  if (view === 'new') {
    return (
      <div>
        <PageHeader title="Support" icon={HelpCircle} />
        <button onClick={() => setView('list')} className="flex items-center gap-1 text-sm text-muted-foreground hover:text-foreground mb-4">
          <ArrowLeft className="h-4 w-4" /> Back to Tickets
        </button>
        <Card className="max-w-lg">
          <CardHeader><CardTitle>New Ticket</CardTitle></CardHeader>
          <CardContent>
            <form onSubmit={handleSubmit(submitNewTicket)} className="space-y-4">
              <div>
                <Label>Category</Label>
                <Select value={category} onValueChange={setCategory}>
                  <SelectTrigger className="mt-1"><SelectValue /></SelectTrigger>
                  <SelectContent>
                    <SelectItem value="general">General</SelectItem>
                    <SelectItem value="bug">Bug Report</SelectItem>
                    <SelectItem value="billing">Billing</SelectItem>
                    <SelectItem value="feature_request">Feature Request</SelectItem>
                    <SelectItem value="integration">Integration Help</SelectItem>
                  </SelectContent>
                </Select>
              </div>
              <div>
                <Label>Subject</Label>
                <Input {...register('subject')} placeholder="Brief summary" className="mt-1" />
                {errors.subject && <p className="text-xs text-destructive mt-1">{errors.subject.message}</p>}
              </div>
              <div>
                <Label>Description</Label>
                <Textarea {...register('description')} placeholder="Describe your issue in detail..." rows={6} className="mt-1" />
                {errors.description && <p className="text-xs text-destructive mt-1">{errors.description.message}</p>}
              </div>
              <Button type="submit" disabled={sending} className="w-full">
                {sending ? 'Submitting...' : <><Send className="h-4 w-4 mr-2" /> Submit Ticket</>}
              </Button>
            </form>
          </CardContent>
        </Card>
      </div>
    )
  }

  // ── Thread View ──
  if (view === 'thread' && activeTicketId) {
    return (
      <div className="flex flex-col h-[calc(100vh-10rem)]">
        <PageHeader title="Support" icon={HelpCircle} />
        <button onClick={() => { setView('list'); setActiveTicketId(null); loadTickets() }} className="flex items-center gap-1 text-sm text-muted-foreground hover:text-foreground mb-4">
          <ArrowLeft className="h-4 w-4" /> Back to Tickets
        </button>
        <Card className="flex-1 flex flex-col max-w-2xl overflow-hidden">
          <CardContent className="flex-1 overflow-y-auto p-4 space-y-3">
            {messages.length === 0 ? (
              <p className="text-sm text-muted-foreground text-center py-8">
                {threadState === 'loading' ? 'Loading messages...'
                  : threadState === 'failed' ? 'Messages could not be loaded. Trying again...'
                  : 'No messages yet.'}
              </p>
            ) : (
              messages.map((msg) => (
                <div key={msg.id} className={cn('flex', isFromCustomer(msg) ? 'justify-end' : 'justify-start')}>
                  <div className={cn(
                    'max-w-[75%] rounded-lg px-3 py-2 text-sm',
                    isFromCustomer(msg)
                      ? 'bg-primary text-primary-foreground'
                      : 'bg-muted'
                  )}>
                    {!isFromCustomer(msg) && (
                      <p className="text-xs font-medium mb-1">{msg.author_name || 'Olli Social support'}</p>
                    )}
                    <p className="whitespace-pre-wrap break-words">{msg.content}</p>
                    <p className={cn(
                      'text-[10px] mt-1',
                      isFromCustomer(msg) ? 'text-primary-foreground/60' : 'text-muted-foreground'
                    )}>
                      {new Date(msg.created_at).toLocaleString()}
                    </p>
                  </div>
                </div>
              ))
            )}
            <div ref={messagesEndRef} />
          </CardContent>
          <div className="border-t p-3 flex gap-2">
            <Input
              value={reply}
              onChange={(e) => setReply(e.target.value)}
              placeholder="Type a reply..."
              onKeyDown={(e) => { if (e.key === 'Enter' && !e.shiftKey) { e.preventDefault(); sendReply() } }}
              disabled={sending}
            />
            <Button onClick={sendReply} disabled={!reply.trim() || sending} size="sm">
              <Send className="h-4 w-4" />
            </Button>
          </div>
        </Card>
      </div>
    )
  }

  // ── Ticket List ──
  return (
    <div>
      <PageHeader title="Support" icon={HelpCircle} />
      <div className="flex items-center justify-between mb-4">
        <p className="text-sm text-muted-foreground">{listFailed ? '' : `${tickets.length} ticket${tickets.length !== 1 ? 's' : ''}`}</p>
        <Button onClick={() => setView('new')} size="sm"><Plus className="h-4 w-4 mr-1" /> New Ticket</Button>
      </div>

      {listFailed ? (
        <Card>
          <CardContent className="flex flex-col items-center gap-4 py-10 text-center">
            <p className="text-sm text-muted-foreground">Your tickets could not be loaded.</p>
            <Button variant="outline" onClick={() => { setLoading(true); loadTickets() }}>Try again</Button>
          </CardContent>
        </Card>
      ) : tickets.length === 0 ? (
        <Card>
          <CardContent className="flex flex-col items-center gap-4 py-10">
            <MessageSquare className="h-10 w-10 text-muted-foreground" />
            <p className="text-sm text-muted-foreground">No support tickets yet.</p>
            <Button onClick={() => setView('new')}><Plus className="h-4 w-4 mr-1" /> Open a Ticket</Button>
          </CardContent>
        </Card>
      ) : (
        <div className="space-y-2">
          {tickets.map((t) => (
            <Card key={t.id} className="cursor-pointer hover:bg-muted/50 transition-colors" onClick={() => openThread(t.id)}>
              <CardContent className="flex items-center justify-between p-4">
                <div className="min-w-0 flex-1">
                  <p className="text-sm font-medium truncate">
                    {ticketPreview(t)}
                  </p>
                  <div className="flex items-center gap-2 mt-1">
                    <Clock className="h-3 w-3 text-muted-foreground" />
                    <span className="text-xs text-muted-foreground">
                      {new Date(t.last_message_at || t.created_at).toLocaleDateString()}
                    </span>
                    {!!t.unread_count && <span className="text-xs font-medium text-primary">{t.unread_count} unread</span>}
                  </div>
                </div>
                <Badge variant={t.status === 'resolved' ? 'secondary' : 'default'} className="ml-3 shrink-0">
                  {statusLabel(t.status)}
                </Badge>
              </CardContent>
            </Card>
          ))}
        </div>
      )}
    </div>
  )
}
