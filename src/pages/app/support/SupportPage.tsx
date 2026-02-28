import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import toast from 'react-hot-toast'
import { HelpCircle, Plus, MessageSquare } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { usePagination } from '@/hooks/usePagination'
import { supportApi } from '@/api/support'
import { PageHeader } from '@/components/shared/PageHeader'
import { EmptyState } from '@/components/shared/EmptyState'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Pagination } from '@/components/shared/Pagination'
import { StatusBadge } from '@/components/shared/StatusBadge'
import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter } from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { formatDate } from '@/lib/utils'

const createSchema = z.object({
subject: z.string().min(1, 'Subject is required'),
body: z.string().min(1, 'Message is required'),
})

type CreateForm = z.infer<typeof createSchema>

export default function SupportPage() {
const { workspaceId, workspaceSlug } = useWorkspace()
const navigate = useNavigate()
const queryClient = useQueryClient()
const { page, goToPage, paginationParams } = usePagination()
const [createOpen, setCreateOpen] = useState(false)

const query = useQuery({
queryKey: ['support_tickets', workspaceId, paginationParams],
queryFn: () => supportApi.list(workspaceId, paginationParams),
enabled: !!workspaceId,
})

const form = useForm<CreateForm>({ resolver: zodResolver(createSchema) })

const createMutation = useMutation({
mutationFn: (data: CreateForm) => supportApi.create(workspaceId, data),
onSuccess: () => {
queryClient.invalidateQueries({ queryKey: ['support_tickets', workspaceId] })
toast.success('Ticket created!')
setCreateOpen(false)
form.reset()
},
onError: () => toast.error('Failed to create ticket'),
})

const tickets = query.data?.tickets || []

return (
<div>
<PageHeader
title="Support"
description="Get help from our team"
action={
<Button onClick={() => setCreateOpen(true)}>
<Plus className="mr-2 h-4 w-4" /> New Ticket
</Button>
}
/>

  {query.isLoading ? (  
    <LoadingSpinner />  
  ) : tickets.length === 0 ? (  
    <EmptyState  
      icon={HelpCircle}  
      title="No support tickets"  
      description="Need help? Create a support ticket and our team will get back to you."  
      actionLabel="Create Ticket"  
      onAction={() => setCreateOpen(true)}  
    />  
  ) : (  
    <>  
      <div className="space-y-3">  
        {tickets.map((ticket) => (  
          <Card  
            key={ticket.id}  
            className="cursor-pointer hover:shadow-sm transition-shadow"  
            onClick={() => navigate(`/app/${workspaceSlug}/support/${ticket.id}`)}  
          >  
            <CardContent className="flex items-center justify-between p-4">  
              <div className="min-w-0 flex-1">  
                <h3 className="font-medium text-sm">{ticket.subject}</h3>  
                <div className="flex items-center gap-3 mt-1">  
                  <StatusBadge status={ticket.status} />  
                  <span className="text-xs text-muted-foreground flex items-center gap-1">  
                    <MessageSquare className="h-3 w-3" /> {ticket.message_count} messages  
                  </span>  
                  <span className="text-xs text-muted-foreground">{formatDate(ticket.created_at)}</span>  
                </div>  
              </div>  
            </CardContent>  
          </Card>  
        ))}  
      </div>  
      <Pagination meta={query.data?.meta} page={page} onPageChange={goToPage} />  
    </>  
  )}

  <Dialog open={createOpen} onOpenChange={setCreateOpen}>  
    <DialogContent>  
      <DialogHeader><DialogTitle>Create Support Ticket</DialogTitle></DialogHeader>  
      <form onSubmit={form.handleSubmit((d) => createMutation.mutate(d))} className="space-y-4">  
        <div className="space-y-2">  
          <Label>Subject</Label>  
          <Input placeholder="Brief description of the issue" {...form.register('subject')} />  
          {form.formState.errors.subject && <p className="text-sm text-destructive">{form.formState.errors.subject.message}</p>}  
        </div>  
        <div className="space-y-2">  
          <Label>Message</Label>  
          <Textarea placeholder="Describe your issue in detail..." className="min-h-[120px]" {...form.register('body')} />  
          {form.formState.errors.body && <p className="text-sm text-destructive">{form.formState.errors.body.message}</p>}  
        </div>  
        <DialogFooter>  
          <Button type="button" variant="outline" onClick={() => setCreateOpen(false)}>Cancel</Button>  
          <Button type="submit" disabled={createMutation.isPending}>  
            {createMutation.isPending ? 'Submitting...' : 'Submit Ticket'}  
          </Button>  
        </DialogFooter>  
      </form>  
    </DialogContent>  
  </Dialog>  
</div>  
)
}

