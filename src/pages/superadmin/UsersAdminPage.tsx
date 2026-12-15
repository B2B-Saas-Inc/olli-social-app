import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { type ColumnDef } from '@tanstack/react-table'
import toast from 'react-hot-toast'
import { Shield, ShieldOff } from 'lucide-react'
import { adminApi } from '@/api/admin'
import { usePagination } from '@/hooks/usePagination'
import { DataTable } from '@/components/shared/DataTable'
import { SearchInput } from '@/components/shared/SearchInput'
import { Pagination } from '@/components/shared/Pagination'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { formatDate, getInitials } from '@/lib/utils'
import type { User } from '@/types'

export default function UsersAdminPage() {
const navigate = useNavigate()
const queryClient = useQueryClient()
const { page, goToPage, paginationParams } = usePagination()
const [search, setSearch] = useState('')

const query = useQuery({
queryKey: ['admin', 'users', { ...paginationParams, search }],
queryFn: () => adminApi.listUsers({ ...paginationParams, search: search || undefined }),
})

const toggleSuperadminMutation = useMutation({
mutationFn: ({ id, superadmin }: { id: string; superadmin: boolean }) =>
adminApi.updateUser(id, { superadmin }),
onSuccess: () => {
queryClient.invalidateQueries({ queryKey: ['admin', 'users'] })
toast.success('User updated')
},
})

const columns: ColumnDef<User>[] = [
{
accessorKey: 'display_name',
header: 'User',
cell: ({ row }) => (
<div className="flex items-center gap-3">
<Avatar className="h-8 w-8">
<AvatarImage src={row.original.photo_url || undefined} />
<AvatarFallback className="text-xs">{getInitials(row.original.display_name || row.original.email)}</AvatarFallback>
</Avatar>
<div>
<p className="font-medium text-sm">{row.original.display_name || '--'}</p>
<p className="text-xs text-muted-foreground">{row.original.email}</p>
</div>
</div>
),
},
{
accessorKey: 'confirmed',
header: 'Confirmed',
cell: ({ row }) => row.original.confirmed
? <Badge variant="secondary" className="bg-status-positive-subtle text-status-positive-text">Yes</Badge>
: <Badge variant="secondary">No</Badge>,
},
{
accessorKey: 'superadmin',
header: 'Super Admin',
cell: ({ row }) => row.original.superadmin
? <Badge>Super Admin</Badge>
: <Badge variant="secondary">User</Badge>,
},
{
accessorKey: 'created_at',
header: 'Joined',
cell: ({ row }) => formatDate(row.original.created_at),
},
{
id: 'actions',
header: '',
cell: ({ row }) => (
<Button
variant="ghost"
size="sm"
onClick={(e) => { e.stopPropagation(); toggleSuperadminMutation.mutate({
id: row.original.id,
superadmin: !row.original.superadmin,
}); }}
disabled={toggleSuperadminMutation.isPending}
>
{row.original.superadmin ? (
<><ShieldOff className="mr-1 h-3 w-3" /> Remove Admin</>
) : (
<><Shield className="mr-1 h-3 w-3" /> Make Admin</>
)}
</Button>
),
},
]

return (
<div>
<div className="flex items-center justify-between mb-6">
<h1 className="text-2xl font-bold">Users</h1>
<SearchInput onSearch={setSearch} placeholder="Search users..." className="w-72" />
</div>

  {query.isLoading ? (  
    <LoadingSpinner />  
  ) : (  
    <>  
      <DataTable columns={columns} data={query.data?.users || []} onRowClick={(user) => navigate(`/superadmin/users/${user.id}`)} />  
      <Pagination meta={query.data?.meta} page={page} onPageChange={goToPage} />  
    </>  
  )}  
</div>  
)
}

