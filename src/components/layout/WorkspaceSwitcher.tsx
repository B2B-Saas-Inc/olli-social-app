import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { ChevronsUpDown, Plus } from 'lucide-react'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import { workspacesApi } from '@/api/workspaces'
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuItem,
  DropdownMenuLabel, DropdownMenuSeparator, DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'
import {
  Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter,
} from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Button } from '@/components/ui/button'

const schema = z.object({
  name: z.string().min(2, 'Name must be at least 2 characters'),
})
type FormData = z.infer<typeof schema>

export function WorkspaceSwitcher() {
  const { currentWorkspace, workspaces, setCurrentWorkspace, setWorkspaces } = useWorkspaceStore()
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const [open, setOpen] = useState(false)

  const { register, handleSubmit, reset, formState: { errors } } = useForm<FormData>({
    resolver: zodResolver(schema),
  })

  const createMutation = useMutation({
    mutationFn: (data: FormData) => workspacesApi.create(data),
    onSuccess: (workspace) => {
      setCurrentWorkspace(workspace)
      setWorkspaces([...workspaces, workspace])
      queryClient.invalidateQueries({ queryKey: ['workspaces'] })
      toast.success(`Workspace "${workspace.name}" created`)
      reset()
      setOpen(false)
      navigate('/')
    },
    onError: () => toast.error('Failed to create workspace'),
  })

  const handleSwitch = (workspace: typeof currentWorkspace) => {
    if (workspace) {
      setCurrentWorkspace(workspace)
      navigate('/')
    }
  }

  return (
    <>
      <DropdownMenu>
        <DropdownMenuTrigger asChild>
          <button className="flex w-full items-center justify-between rounded-lg bg-white/10 px-3 py-2 text-sm text-white hover:bg-white/20 transition-colors">
            {currentWorkspace?.logo_url && (
              <img src={currentWorkspace.logo_url} alt={currentWorkspace.name} className="mr-2 h-5 w-5 shrink-0 rounded object-cover" />
            )}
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
                <div className="flex h-6 w-6 shrink-0 items-center justify-center rounded overflow-hidden bg-primary text-xs font-bold text-white">
                  {ws.logo_url
                    ? <img src={ws.logo_url} alt={ws.name} className="h-full w-full object-cover" />
                    : ws.name.charAt(0).toUpperCase()
                  }
                </div>
                <span className="truncate">{ws.name}</span>
              </div>
            </DropdownMenuItem>
          ))}
          <DropdownMenuSeparator />
          <DropdownMenuItem onSelect={(e) => { e.preventDefault(); setOpen(true) }}>
            <Plus className="mr-2 h-4 w-4" />
            New Workspace
          </DropdownMenuItem>
        </DropdownMenuContent>
      </DropdownMenu>

      <Dialog open={open} onOpenChange={setOpen}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Create Workspace</DialogTitle>
          </DialogHeader>
          <form onSubmit={handleSubmit((d) => createMutation.mutate(d))}>
            <div className="space-y-4 py-2">
              <div className="space-y-1">
                <Label htmlFor="ws-name">Workspace name</Label>
                <Input id="ws-name" placeholder="Acme Inc." {...register('name')} />
                {errors.name && <p className="text-sm text-destructive">{errors.name.message}</p>}
              </div>
            </div>
            <DialogFooter className="mt-4">
              <Button type="button" variant="outline" onClick={() => setOpen(false)}>Cancel</Button>
              <Button type="submit" disabled={createMutation.isPending}>
                {createMutation.isPending ? 'Creating…' : 'Create Workspace'}
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>
    </>
  )
}
