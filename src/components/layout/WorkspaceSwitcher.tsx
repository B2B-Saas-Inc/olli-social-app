import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { ChevronsUpDownIcon, PlusIcon } from '@olli-social/icons/react'
import { cn } from '@/lib/utils'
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

export function WorkspaceSwitcher({ compact = false }: { compact?: boolean }) {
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
          <button
            type="button"
            aria-label={compact ? `Workspace: ${currentWorkspace?.name ?? 'none selected'}. Switch workspace` : undefined}
            title={compact ? currentWorkspace?.name : undefined}
            className={cn(
              'flex w-full items-center gap-2.5 rounded-lg border border-border-default bg-surface-raised p-2 text-start text-sm text-text-primary hover:bg-fill-ghost-neutral-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-focus-ring',
              compact && 'justify-center border-transparent p-[7px]',
            )}
          >
            <span className="grid h-6 w-6 shrink-0 place-items-center overflow-hidden rounded-md bg-fill-strong text-xs font-semibold text-text-on-brand">
              {currentWorkspace?.logo_url
                ? <img src={currentWorkspace.logo_url} alt="" className="h-full w-full object-cover" />
                : (currentWorkspace?.name ?? '?').charAt(0).toUpperCase()}
            </span>
            <span className={cn('olli-nav-label min-w-0 flex-1 truncate font-medium', compact && 'sr-only')}>
              {currentWorkspace?.name || 'Select workspace'}
            </span>
            {!compact && <ChevronsUpDownIcon className="olli-nav-label shrink-0 text-icon-secondary" aria-hidden />}
          </button>
        </DropdownMenuTrigger>
        <DropdownMenuContent className="w-56" align="start" side="bottom">
          <DropdownMenuLabel>Workspaces</DropdownMenuLabel>
          <DropdownMenuSeparator />
          {workspaces.map((ws) => (
            <DropdownMenuItem
              key={ws.id}
              onClick={() => handleSwitch(ws)}
              className={ws.id === currentWorkspace?.id ? 'bg-accent' : ''}
            >
              <div className="flex items-center gap-2">
                <div className="flex h-6 w-6 shrink-0 items-center justify-center rounded overflow-hidden bg-primary text-xs font-bold text-text-on-brand">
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
            <PlusIcon className="mr-2" aria-hidden />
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
