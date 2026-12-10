import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { X, Send } from 'lucide-react'
import { adminApi } from '@/api/admin'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Input } from '@/components/ui/input'
import { Textarea } from '@/components/ui/textarea'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import type { AdminSupportTicket } from '@/types/admin'

const priorityLabels: Record<number, { label: string; color: string }> = {
  0: { label: 'Low', color: 'bg-surface-muted text-text-primary' },
  1: { label: 'Medium', color: 'bg-status-warning-subtle text-status-warning-text' },
  2: { label: 'High', color: 'bg-status-warning-subtle text-status-warning-text' },
  3: { label: 'Urgent', color: 'bg-status-negative-subtle text-status-negative-text' },
}

const statusLabels: Record<string, string> = {
  open: 'Open',
  in_progress: 'In Progress',
  resolved: 'Resolved',
  closed: 'Closed',
}

export default function SupportQueuePage() {
  const queryClient = useQueryClient()
  const [statusFilter, setStatusFilter] = useState<string>('')
  const [priorityFilter, setPriorityFilter] = useState<string>('')
  const [search, setSearch] = useState('')
  const [selectedTicketId, setSelectedTicketId] = useState<string | null>(null)
  const [replyText, setReplyText] = useState('')

  const ticketsQ = useQuery({
    queryKey: ['admin', 'support_tickets', { status: statusFilter, priority: priorityFilter, q: search }],
    queryFn: () => adminApi.listSupportTickets({
      status: statusFilter || undefined,
      priority: priorityFilter || undefined,
      q: search || undefined,
      per_page: 50,
    }),
  })

  const ticketDetailQ = useQuery({
    queryKey: ['admin', 'support_ticket', selectedTicketId],
    queryFn: () => adminApi.getSupportTicket(selectedTicketId!),
    enabled: !!selectedTicketId,
  })

  const updateMut = useMutation({
    mutationFn: ({ id, data }: { id: string; data: any }) => adminApi.updateSupportTicket(id, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'support_tickets'] })
      queryClient.invalidateQueries({ queryKey: ['admin', 'support_ticket', selectedTicketId] })
      toast.success('Ticket updated')
    },
  })

  const replyMut = useMutation({
    mutationFn: ({ id, body }: { id: string; body: string }) => adminApi.replySupportTicket(id, body),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'support_ticket', selectedTicketId] })
      queryClient.invalidateQueries({ queryKey: ['admin', 'support_tickets'] })
      setReplyText('')
      toast.success('Reply sent')
    },
  })

  const tickets = ticketsQ.data?.tickets || []
  const detail = ticketDetailQ.data
  const openCount = tickets.filter(t => t.status === 'open').length
  const inProgressCount = tickets.filter(t => t.status === 'in_progress').length
  const resolvedCount = tickets.filter(t => t.status === 'resolved').length

  return (
    <div className="flex gap-4">
      <div className={`flex-1 ${selectedTicketId ? 'max-w-[60%]' : ''}`}>
        <div className="flex items-center justify-between mb-6">
          <h1 className="text-2xl font-bold">Support Queue</h1>
          <div className="flex gap-3 text-sm">
            <span className="text-status-negative-text font-medium">Open: {openCount}</span>
            <span className="text-status-warning-text font-medium">In Progress: {inProgressCount}</span>
            <span className="text-status-positive-text font-medium">Resolved: {resolvedCount}</span>
          </div>
        </div>

        <div className="flex gap-2 mb-4">
          <Input placeholder="Search tickets..." value={search} onChange={(e) => setSearch(e.target.value)} className="max-w-xs" />
          <Select value={statusFilter} onValueChange={(v) => setStatusFilter(v === 'all' ? '' : v)}>
            <SelectTrigger className="w-40"><SelectValue placeholder="Status" /></SelectTrigger>
            <SelectContent>
              <SelectItem value="all">All Statuses</SelectItem>
              <SelectItem value="open">Open</SelectItem>
              <SelectItem value="in_progress">In Progress</SelectItem>
              <SelectItem value="resolved">Resolved</SelectItem>
              <SelectItem value="closed">Closed</SelectItem>
            </SelectContent>
          </Select>
          <Select value={priorityFilter} onValueChange={(v) => setPriorityFilter(v === 'all' ? '' : v)}>
            <SelectTrigger className="w-40"><SelectValue placeholder="Priority" /></SelectTrigger>
            <SelectContent>
              <SelectItem value="all">All Priorities</SelectItem>
              <SelectItem value="0">Low</SelectItem>
              <SelectItem value="1">Medium</SelectItem>
              <SelectItem value="2">High</SelectItem>
              <SelectItem value="3">Urgent</SelectItem>
            </SelectContent>
          </Select>
        </div>

        <Card>
          <CardContent className="p-0">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Priority</TableHead>
                  <TableHead>Subject</TableHead>
                  <TableHead>Workspace</TableHead>
                  <TableHead>User</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead>Messages</TableHead>
                  <TableHead>Created</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {tickets.length === 0 ? (
                  <TableRow><TableCell colSpan={7} className="text-center text-muted-foreground py-8">No tickets found.</TableCell></TableRow>
                ) : (
                  tickets.map((ticket) => {
                    const p = priorityLabels[ticket.priority] || priorityLabels[1]
                    return (
                      <TableRow
                        key={ticket.id}
                        className={`cursor-pointer hover:bg-muted/50 ${selectedTicketId === ticket.id ? 'bg-muted' : ''}`}
                        onClick={() => setSelectedTicketId(ticket.id)}
                      >
                        <TableCell><span className={`inline-block px-2 py-0.5 rounded text-xs font-medium ${p.color}`}>{p.label}</span></TableCell>
                        <TableCell className="font-medium max-w-[200px] truncate">{ticket.subject}</TableCell>
                        <TableCell className="text-sm">{ticket.workspace_name ?? '--'}</TableCell>
                        <TableCell className="text-sm">{ticket.user_display_name || ticket.user_email}</TableCell>
                        <TableCell><Badge variant={ticket.status === 'open' ? 'destructive' : ticket.status === 'in_progress' ? 'default' : 'secondary'}>{statusLabels[ticket.status] || ticket.status}</Badge></TableCell>
                        <TableCell>{ticket.message_count}</TableCell>
                        <TableCell className="text-sm text-muted-foreground">{new Date(ticket.created_at).toLocaleDateString()}</TableCell>
                      </TableRow>
                    )
                  })
                )}
              </TableBody>
            </Table>
          </CardContent>
        </Card>
      </div>

      {selectedTicketId && detail && (
        <div className="w-[40%] border-l border-border pl-4">
          <div className="flex items-center justify-between mb-4">
            <h2 className="text-lg font-semibold">Ticket Detail</h2>
            <button onClick={() => setSelectedTicketId(null)} className="text-muted-foreground hover:text-foreground">
              <X className="h-5 w-5" />
            </button>
          </div>

          <Card className="mb-4">
            <CardContent className="p-4 space-y-3">
              <h3 className="font-medium">{detail.subject}</h3>
              <div className="grid grid-cols-2 gap-2 text-sm">
                <div><span className="text-muted-foreground">Workspace:</span> {detail.workspace_name}</div>
                <div><span className="text-muted-foreground">User:</span> {detail.user_display_name || detail.user_email}</div>
              </div>
              <div className="flex gap-2">
                <Select value={detail.status} onValueChange={(v) => updateMut.mutate({ id: detail.id, data: { status: v } })}>
                  <SelectTrigger className="w-36"><SelectValue /></SelectTrigger>
                  <SelectContent>
                    <SelectItem value="open">Open</SelectItem>
                    <SelectItem value="in_progress">In Progress</SelectItem>
                    <SelectItem value="resolved">Resolved</SelectItem>
                    <SelectItem value="closed">Closed</SelectItem>
                  </SelectContent>
                </Select>
                <Select value={String(detail.priority)} onValueChange={(v) => updateMut.mutate({ id: detail.id, data: { priority: parseInt(v) } })}>
                  <SelectTrigger className="w-32"><SelectValue /></SelectTrigger>
                  <SelectContent>
                    <SelectItem value="0">Low</SelectItem>
                    <SelectItem value="1">Medium</SelectItem>
                    <SelectItem value="2">High</SelectItem>
                    <SelectItem value="3">Urgent</SelectItem>
                  </SelectContent>
                </Select>
              </div>
            </CardContent>
          </Card>

          <Card className="mb-4">
            <CardHeader><CardTitle className="text-sm">Messages ({detail.messages?.length ?? 0})</CardTitle></CardHeader>
            <CardContent className="max-h-80 overflow-y-auto space-y-3">
              {(detail.messages || []).map((msg) => (
                <div key={msg.id} className="border border-border rounded-lg p-3">
                  <div className="flex items-center justify-between mb-1">
                    <span className="text-sm font-medium">{msg.user_display_name || msg.user_email || 'Unknown'}</span>
                    <span className="text-xs text-muted-foreground">{new Date(msg.created_at).toLocaleString()}</span>
                  </div>
                  <p className="text-sm whitespace-pre-wrap">{msg.body}</p>
                </div>
              ))}
            </CardContent>
          </Card>

          <div className="space-y-2">
            <Textarea placeholder="Write a reply..." value={replyText} onChange={(e) => setReplyText(e.target.value)} rows={3} />
            <div className="flex gap-2">
              <Button
                onClick={() => replyMut.mutate({ id: detail.id, body: replyText })}
                disabled={!replyText.trim() || replyMut.isPending}
                className="flex-1"
              >
                <Send className="h-4 w-4 mr-1" /> Send Reply
              </Button>
              <Button
                variant="outline"
                onClick={() => updateMut.mutate({ id: detail.id, data: { status: 'closed' } })}
              >
                Close Ticket
              </Button>
            </div>
          </div>
        </div>
      )}
    </div>
  )
}

