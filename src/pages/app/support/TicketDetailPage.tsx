import { useParams, Link } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useForm } from 'react-hook-form'
import { z } from 'zod'
import { zodResolver } from '@hookform/resolvers/zod'
import toast from 'react-hot-toast'
import { ArrowLeft, Send } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useAuthStore } from '@/stores/authStore'
import { supportApi } from '@/api/support'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { StatusBadge } from '@/components/shared/StatusBadge'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Textarea } from '@/components/ui/textarea'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { formatDateTime, getInitials } from '@/lib/utils'

const replySchema = z.object({ body: z.string().min(1, 'Message is required') })
type ReplyForm = z.infer<typeof replySchema>

export default function TicketDetailPage() {
const { ticketId } = useParams<{ ticketId: string }>()
const { workspaceId, workspaceSlug } = useWorkspace()
const currentUser = useAuthStore((s) => s.user)
const queryClient = useQueryClient()

const ticketQuery = useQuery({
queryKey: ['support_ticket', workspaceId, ticketId],
queryFn: () => supportApi.get(workspaceId, ticketId!),
enabled: !!workspaceId && !!ticketId,
})

const messagesQuery = useQuery({
queryKey: ['support_messages', workspaceId, ticketId],
queryFn: () => supportApi.listMessages(workspaceId, ticketId!),
enabled: !!workspaceId && !!ticketId,
})

const form = useForm<ReplyForm>({ resolver: zodResolver(replySchema) })

const replyMutation = useMutation({
mutationFn: (data: ReplyForm) => supportApi.createMessage(workspaceId, ticketId!, data),
onSuccess: () => {
queryClient.invalidateQueries({ queryKey: ['support_messages', workspaceId, ticketId] })
queryClient.invalidateQueries({ queryKey: ['support_ticket', workspaceId, ticketId] })
toast.success('Reply sent')
form.reset()
},
onError: () => toast.error('Failed to send reply'),
})

const ticket = ticketQuery.data
const messages = messagesQuery.data || []

if (ticketQuery.isLoading) return <LoadingSpinner />

return (
<div className="max-w-3xl mx-auto">
<div className="mb-4">
<Link to={`/app/${workspaceSlug}/support`} className="text-sm text-muted-foreground hover:text-foreground flex items-center gap-1">
<ArrowLeft className="h-4 w-4" /> Back to Support
</Link>
</div>

  {ticket && (  
    <>  
      <div className="flex items-center justify-between mb-6">  
        <div>  
          <h1 className="text-2xl font-bold">{ticket.subject}</h1>  
          <p className="text-sm text-muted-foreground mt-1">{formatDateTime(ticket.created_at)}</p>  
        </div>  
        <StatusBadge status={ticket.status} />  
      </div>

      {/* Messages */}  
      <div className="space-y-4 mb-6">  
        {messages.map((msg) => {  
          const isMe = msg.user?.id === currentUser?.id  
          return (  
            <Card key={msg.id} className={isMe ? 'border-primary/20 bg-primary/5' : ''}>  
              <CardContent className="p-4">  
                <div className="flex items-center gap-3 mb-2">  
                  <Avatar className="h-8 w-8">  
                    <AvatarImage src={msg.user?.photo_url || undefined} />  
                    <AvatarFallback className="text-xs">{getInitials(msg.user?.display_name || msg.user?.email)}</AvatarFallback>  
                  </Avatar>  
                  <div>  
                    <p className="text-sm font-medium">{msg.user?.display_name || msg.user?.email || 'Support'}</p>  
                    <p className="text-xs text-muted-foreground">{formatDateTime(msg.created_at)}</p>  
                  </div>  
                </div>  
                <p className="text-sm whitespace-pre-wrap pl-11">{msg.body}</p>  
              </CardContent>  
            </Card>  
          )  
        })}  
      </div>

      {/* Reply form */}  
      {ticket.status !== 'closed' && (  
        <Card>  
          <CardContent className="p-4">  
            <form onSubmit={form.handleSubmit((d) => replyMutation.mutate(d))} className="space-y-3">  
              <Textarea placeholder="Type your reply..." className="min-h-[100px]" {...form.register('body')} />  
              {form.formState.errors.body && <p className="text-sm text-destructive">{form.formState.errors.body.message}</p>}  
              <div className="flex justify-end">  
                <Button type="submit" disabled={replyMutation.isPending}>  
                  <Send className="mr-2 h-4 w-4" />  
                  {replyMutation.isPending ? 'Sending...' : 'Send Reply'}  
                </Button>  
              </div>  
            </form>  
          </CardContent>  
        </Card>  
      )}  
    </>  
  )}  
</div>  
)
}

