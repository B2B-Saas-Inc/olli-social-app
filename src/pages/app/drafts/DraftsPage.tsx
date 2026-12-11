import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { FileText, Plus, Edit, Trash2 } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { usePagination } from '@/hooks/usePagination'
import { draftsApi } from '@/api/drafts'
import { automationsApi } from '@/api/automations'
import { useRole } from '@/hooks/useRole'
import { apiErrorMessage } from '@/utils/apiError'
import { PageHeader } from '@/components/shared/PageHeader'
import { EmptyState } from '@/components/shared/EmptyState'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Pagination } from '@/components/shared/Pagination'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import { Badge } from '@/components/ui/badge'
import { formatDate, platformColor, truncate } from '@/lib/utils'
import { displayText } from '@/lib/mentions'

export default function DraftsPage() {
const { workspaceId } = useWorkspace()
const navigate = useNavigate()
const queryClient = useQueryClient()
const { page, goToPage, paginationParams } = usePagination()
const [deleteId, setDeleteId] = useState<string | null>(null)
const { isAdmin } = useRole()

const query = useQuery({
queryKey: ['drafts', workspaceId, paginationParams],
queryFn: () => draftsApi.list(workspaceId, paginationParams),
enabled: !!workspaceId,
})

const deleteMutation = useMutation({
mutationFn: (id: string) => draftsApi.destroy(workspaceId, id),
onSuccess: () => {
queryClient.invalidateQueries({ queryKey: ['drafts', workspaceId] })
toast.success('Draft deleted')
setDeleteId(null)
},
})

// A held automation's draft waits for an admin; approving schedules it (spec 11.5).
const approveMutation = useMutation({
mutationFn: (id: string) => automationsApi.approveDraft(workspaceId, id),
onSuccess: ({ warnings }) => {
queryClient.invalidateQueries({ queryKey: ['drafts', workspaceId] })
queryClient.invalidateQueries({ queryKey: ['automations', workspaceId] })
toast.success(warnings[0]?.message ?? 'Approved and scheduled.')
},
onError: (error) => toast.error(apiErrorMessage(error, 'That did not work. Try again.')),
})

const drafts = query.data?.drafts || []

return (
<div>
<PageHeader
title="Drafts"
description="Your saved drafts ready to publish"
action={
<Button onClick={() => navigate('/compose')}>
<Plus className="mr-2 h-4 w-4" /> New Draft
</Button>
}
/>

  {query.isLoading ? (  
    <LoadingSpinner />  
  ) : drafts.length === 0 ? (  
    <EmptyState  
      icon={FileText}  
      title="No drafts"  
      description="Create your first draft to get started with content creation."  
      actionLabel="Create Draft"  
      onAction={() => navigate('/compose')}  
    />  
  ) : (  
    <>  
      <div className="space-y-3">  
        {drafts.map((draft) => (  
          <Card key={draft.id} className="hover:shadow-sm transition-shadow">  
            <CardContent className="flex items-center justify-between p-4">  
              <div className="min-w-0 flex-1 mr-4">  
                <p className="text-sm line-clamp-2">{truncate(displayText(draft.content || Object.values(draft.variants ?? {}).find((v) => v?.content)?.content || ''), 200)}</p>  
                <div className="flex items-center gap-3 mt-2">  
                  <Badge variant="secondary" className={platformColor(draft.platform ?? '')}>  
                    {draft.platform ?? 'All networks'}  
                  </Badge>  
                  {draft.approval_state === 'waiting' && (
                    <Badge variant="outline" className="border-border-brand-subtle bg-fill-brand-subtle text-text-on-subtle">
                      Waiting for approval
                    </Badge>
                  )}
                  {draft.scheduled_for && (  
                    <span className="text-xs text-muted-foreground">  
                      Scheduled: {formatDate(draft.scheduled_for, 'MMM d, yyyy h:mm a')}  
                    </span>  
                  )}  
                  <span className="text-xs text-muted-foreground">  
                    Created: {formatDate(draft.created_at)}  
                  </span>  
                </div>  
              </div>  
              <div className="flex items-center gap-1 shrink-0">  
                {draft.approval_state === 'waiting' && isAdmin && (
                  <Button size="sm" onClick={() => approveMutation.mutate(draft.id)} disabled={approveMutation.isPending}>
                    Approve
                  </Button>
                )}
                <Button  
                  variant="ghost"  
                  size="icon"  
                  onClick={() => navigate(`/compose?draft=${draft.id}`)}  
                >  
                  <Edit className="h-4 w-4" />  
                </Button>  
                <Button  
                  variant="ghost"  
                  size="icon"  
                  className="hover:text-destructive"  
                  onClick={() => setDeleteId(draft.id)}  
                >  
                  <Trash2 className="h-4 w-4" />  
                </Button>  
              </div>  
            </CardContent>  
          </Card>  
        ))}  
      </div>  
      <Pagination meta={query.data?.meta} page={page} onPageChange={goToPage} />  
    </>  
  )}

  <ConfirmDialog  
    open={!!deleteId}  
    onOpenChange={() => setDeleteId(null)}  
    title="Delete Draft"  
    description="Are you sure you want to delete this draft? This action cannot be undone."  
    confirmLabel="Delete"  
    onConfirm={() => deleteId && deleteMutation.mutate(deleteId)}  
    loading={deleteMutation.isPending}  
  />  
</div>  
)
}

