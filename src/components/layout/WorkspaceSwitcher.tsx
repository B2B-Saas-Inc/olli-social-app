import { useNavigate } from 'react-router-dom'
import { ChevronsUpDown, Plus } from 'lucide-react'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import {
DropdownMenu, DropdownMenuContent, DropdownMenuItem,
DropdownMenuLabel, DropdownMenuSeparator, DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'

export function WorkspaceSwitcher() {
const { currentWorkspace, workspaces, setCurrentWorkspace } = useWorkspaceStore()
const navigate = useNavigate()

const handleSwitch = (workspace: typeof currentWorkspace) => {
if (workspace) {
setCurrentWorkspace(workspace)
navigate(`/app/${workspace.slug}/dashboard`)
}
}

return (
<DropdownMenu>
<DropdownMenuTrigger asChild>
<button className="flex w-full items-center justify-between rounded-lg bg-white/10 px-3 py-2 text-sm text-white hover:bg-white/20 transition-colors">
<span className="truncate font-medium">
{currentWorkspace?.name || 'Select workspace'}
</span>
<ChevronsUpDown className="ml-2 h-4 w-4 shrink-0 opacity-50" />
</button>
</DropdownMenuTrigger>
<DropdownMenuContent className="w-56" align="start">
<DropdownMenuLabel>Workspaces</DropdownMenuLabel>
<DropdownMenuSeparator />
{workspaces.map((ws) => (
<DropdownMenuItem
key={ws.id}
onClick={() => handleSwitch(ws)}
className={ws.id === currentWorkspace?.id ? 'bg-accent' : ''}
>
<div className="flex items-center gap-2">
<div className="flex h-6 w-6 items-center justify-center rounded bg-primary text-xs font-bold text-white">
{ws.name.charAt(0).toUpperCase()}
</div>
<span className="truncate">{ws.name}</span>
</div>
</DropdownMenuItem>
))}
<DropdownMenuSeparator />
<DropdownMenuItem onClick={() => navigate('/onboarding')}>
<Plus className="mr-2 h-4 w-4" />
New Workspace
</DropdownMenuItem>
</DropdownMenuContent>
</DropdownMenu>
)
}

