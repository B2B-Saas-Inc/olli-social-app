import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { type ColumnDef } from '@tanstack/react-table'
import toast from 'react-hot-toast'
import { Building2, Ban, CheckCircle } from 'lucide-react'
import { adminApi } from '@/api/admin'
import { usePagination } from '@/hooks/usePagination'
import { DataTable } from '@/components/shared/DataTable'
import { SearchInput } from '@/components/shared/SearchInput'
import { Pagination } from '@/components/shared/Pagination'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { StatusBadge } from '@/components/shared/StatusBadge'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { formatDate } from '@/lib/utils'
import type { Workspace } from '@/types'

export default function WorkspacesAdminPage() {
const navigate = useNavigate()
const queryClient = useQueryClient()
const { page, goToPage, paginationParams } = usePagination()
const [search, setSearch] = useState('')

const query = useQuery({
queryKey: ['admin', 'workspaces', { ...paginationParams, search }],
queryFn: () => adminApi.listWorkspaces({ ...paginationParams, search: search || undefined }),
})

const suspendMutation = useMutation({
mutationFn: (id: string) => adminApi.suspendWorkspace(id),
onSuccess: () => {
queryClient.invalidateQueries({ queryKey: ['admin', 'workspaces'] })
toast.success('Workspace suspended')
},
})

const unsuspendMutation = useMutation({
mutationFn: (id: string) => adminApi.unsuspendWorkspace(id),
onSuccess: () => {
queryClient.invalidateQueries({ queryKey: ['admin', 'workspaces'] })
toast.success('Workspace unsuspended')
},
})

const columns: ColumnDef<Workspace>[] = [
{
accessorKey: 'name',
header: 'Name',
cell: ({ row }) => (
<div>
<p className="font-medium text-sm">{row.original.name}</p>
<p className="text-xs text-muted-foreground">{row.original.slug}</p>
</div>
),
},
{
accessorKey: 'active_member_count',
header: 'Members',
},
{
accessorKey: 'current_plan_name',
header: 'Plan',
cell: ({ row }) => <Badge variant="secondary">{row.original.current_plan_name || 'Free'}</Badge>,
},
{
accessorKey: 'suspended',
header: 'Status',
cell: ({ row }) => row.original.suspended
? <Badge variant="destructive">Suspended</Badge>
: <Badge variant="secondary" className="bg-status-positive-subtle text-status-positive-text">Active</Badge>,
},
{
accessorKey: 'created_at',
header: 'Created',
cell: ({ row }) => formatDate(row.original.created_at),
},
{
id: 'actions',
header: '',
cell: ({ row }) => (
<div className="flex gap-1" onClick={(e) => e.stopPropagation()}>
{row.original.suspended ? (
<Button
variant="ghost"
size="sm"
onClick={() => unsuspendMutation.mutate(row.original.id)}
disabled={unsuspendMutation.isPending}
>
<CheckCircle className="mr-1 h-3 w-3" /> Unsuspend
</Button>
) : (
<Button
variant="ghost"
size="sm"
className="text-destructive hover:text-destructive"
onClick={() => suspendMutation.mutate(row.original.id)}
disabled={suspendMutation.isPending}
>
<Ban className="mr-1 h-3 w-3" /> Suspend
</Button>
)}
</div>
),
},
]

return (
<div>
<div className="flex items-center justify-between mb-6">
<h1 className="text-2xl font-bold">Workspaces</h1>
<SearchInput onSearch={setSearch} placeholder="Search workspaces..." className="w-72" />
</div>

  {query.isLoading ? (  
    <LoadingSpinner />  
  ) : (  
    <>  
      <DataTable columns={columns} data={query.data?.workspaces || []} onRowClick={(ws) => navigate(`/superadmin/workspaces/${ws.id}`)} />  
      <Pagination meta={query.data?.meta} page={page} onPageChange={goToPage} />  
    </>  
  )}  
</div>  
)
}

