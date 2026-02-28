import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { Bell, Send } from 'lucide-react'
import { adminApi } from '@/api/admin'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Input } from '@/components/ui/input'
import { Textarea } from '@/components/ui/textarea'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import {
  Dialog, DialogContent, DialogDescription, DialogFooter,
  DialogHeader, DialogTitle, DialogTrigger
} from '@/components/ui/dialog'
import { Label } from '@/components/ui/label'
import { Checkbox } from '@/components/ui/checkbox'

export default function AdminNotificationsPage() {
  const queryClient = useQueryClient()
  const [showModal, setShowModal] = useState(false)
  const [title, setTitle] = useState('')
  const [message, setMessage] = useState('')
  const [targetAll, setTargetAll] = useState(true)
  const [targetWorkspaceIds, setTargetWorkspaceIds] = useState('')
  const [channels, setChannels] = useState<string[]>(['in_app'])

  const notifQ = useQuery({
    queryKey: ['admin', 'notifications'],
    queryFn: () => adminApi.listAdminNotifications(),
  })

  const statsQ = useQuery({
    queryKey: ['admin', 'notification_stats'],
    queryFn: () => adminApi.getNotificationStats(),
  })

  const sendMut = useMutation({
    mutationFn: (data: { title: string; message: string; target: 'all' | string[]; channels: string[] }) =>
      adminApi.sendAnnouncement(data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'notifications'] })
      toast.success('Announcement sent')
      setShowModal(false)
      setTitle('')
      setMessage('')
    },
    onError: () => toast.error('Failed to send announcement'),
  })

  const deliveryStats = notifQ.data?.delivery_stats
  const notifications = notifQ.data?.notifications || []

  const toggleChannel = (ch: string) => {
    setChannels((prev) => prev.includes(ch) ? prev.filter((c) => c !== ch) : [...prev, ch])
  }

  const handleSend = () => {
    if (!title.trim() || !message.trim()) {
      toast.error('Title and message are required')
      return
    }
    const target = targetAll ? 'all' as const : targetWorkspaceIds.split(',').map((s) => s.trim()).filter(Boolean)
    sendMut.mutate({ title, message, target, channels })
  }

  return (
    <div>
      <div className="flex items-center justify-between mb-6">
        <h1 className="text-2xl font-bold">Notification Center</h1>
        <Dialog open={showModal} onOpenChange={setShowModal}>
          <DialogTrigger asChild>
            <Button><Send className="h-4 w-4 mr-2" /> Send Announcement</Button>
          </DialogTrigger>
          <DialogContent className="max-w-lg">
            <DialogHeader>
              <DialogTitle>Send Platform Announcement</DialogTitle>
              <DialogDescription>This will create in-app notifications for target users.</DialogDescription>
            </DialogHeader>
            <div className="space-y-4 py-4">
              <div>
                <Label htmlFor="ann-title">Title</Label>
                <Input id="ann-title" value={title} onChange={(e) => setTitle(e.target.value)} placeholder="Announcement title" />
              </div>
              <div>
                <Label htmlFor="ann-message">Message</Label>
                <Textarea id="ann-message" value={message} onChange={(e) => setMessage(e.target.value)} placeholder="Announcement body..." rows={4} />
              </div>
              <div>
                <Label>Target</Label>
                <div className="flex gap-4 mt-1">
                  <label className="flex items-center gap-2 text-sm">
                    <input type="radio" checked={targetAll} onChange={() => setTargetAll(true)} /> All Users
                  </label>
                  <label className="flex items-center gap-2 text-sm">
                    <input type="radio" checked={!targetAll} onChange={() => setTargetAll(false)} /> Specific Workspaces
                  </label>
                </div>
                {!targetAll && (
                  <Input className="mt-2" value={targetWorkspaceIds} onChange={(e) => setTargetWorkspaceIds(e.target.value)} placeholder="Comma-separated workspace IDs" />
                )}
              </div>
              <div>
                <Label>Channels</Label>
                <div className="flex gap-4 mt-1">
                  {['in_app', 'slack', 'email'].map((ch) => (
                    <label key={ch} className="flex items-center gap-2 text-sm">
                      <Checkbox checked={channels.includes(ch)} onCheckedChange={() => toggleChannel(ch)} />
                      {ch === 'in_app' ? 'In-App' : ch.charAt(0).toUpperCase() + ch.slice(1)}
                    </label>
                  ))}
                </div>
              </div>
            </div>
            <DialogFooter>
              <Button variant="outline" onClick={() => setShowModal(false)}>Cancel</Button>
              <Button onClick={handleSend} disabled={sendMut.isPending}>
                {sendMut.isPending ? 'Sending...' : 'Send Announcement'}
              </Button>
            </DialogFooter>
          </DialogContent>
        </Dialog>
      </div>

      <div className="grid gap-4 md:grid-cols-4 mb-6">
        <Card>
          <CardContent className="p-4">
            <p className="text-sm text-muted-foreground">Total Sent (Month)</p>
            <p className="text-2xl font-bold">{deliveryStats?.total_sent ?? '--'}</p>
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <p className="text-sm text-muted-foreground">In-App Sent</p>
            <p className="text-2xl font-bold">{deliveryStats?.in_app_sent ?? '--'}</p>
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <p className="text-sm text-muted-foreground">Read Count</p>
            <p className="text-2xl font-bold">{deliveryStats?.read_count ?? '--'}</p>
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <p className="text-sm text-muted-foreground">Read Rate</p>
            <p className="text-2xl font-bold">{deliveryStats?.read_rate ?? 0}%</p>
          </CardContent>
        </Card>
      </div>

      <Card>
        <CardHeader><CardTitle>Recent Announcements</CardTitle></CardHeader>
        <CardContent>
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>Title</TableHead>
                <TableHead>Message</TableHead>
                <TableHead>Type</TableHead>
                <TableHead>Read</TableHead>
                <TableHead>Date</TableHead>
              </TableRow>
            </TableHeader>
            <TableBody>
              {notifications.length === 0 ? (
                <TableRow><TableCell colSpan={5} className="text-center text-muted-foreground py-8">No notifications yet.</TableCell></TableRow>
              ) : (
                notifications.map((n) => (
                  <TableRow key={n.id}>
                    <TableCell className="font-medium">{n.title}</TableCell>
                    <TableCell className="max-w-[250px] truncate text-sm">{n.body ?? '--'}</TableCell>
                    <TableCell><Badge variant="secondary">{n.notification_type}</Badge></TableCell>
                    <TableCell>{n.read ? <Badge variant="default">Read</Badge> : <Badge variant="outline">Unread</Badge>}</TableCell>
                    <TableCell className="text-sm text-muted-foreground">{new Date(n.created_at).toLocaleDateString()}</TableCell>
                  </TableRow>
                ))
              )}
            </TableBody>
          </Table>
        </CardContent>
      </Card>
    </div>
  )
}

