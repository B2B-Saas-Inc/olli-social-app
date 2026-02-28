import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useForm, useFieldArray } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import toast from 'react-hot-toast'
import { Plus, Trash2, Pencil } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { icpsApi, industriesApi } from '@/api/targeting'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Badge } from '@/components/ui/badge'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter } from '@/components/ui/dialog'
import { formatDate } from '@/lib/utils'
import type { ICP } from '@/types'

// ── Schemas ──

const industrySchema = z.object({
  name: z.string().min(1, 'Name is required').max(100),
})
type IndustryForm = z.infer<typeof industrySchema>

const icpSchema = z.object({
  name: z.string().min(1, 'Name is required').max(100),
  criteria: z.array(z.object({
    key: z.string().min(1, 'Key is required'),
    value: z.string().min(1, 'Value is required'),
  })),
})
type IcpForm = z.infer<typeof icpSchema>

// ── Helpers ──

function criteriaToRecord(pairs: { key: string; value: string }[]): Record<string, string> {
  return Object.fromEntries(pairs.map(({ key, value }) => [key, value]))
}

function recordToPairs(record: Record<string, unknown>): { key: string; value: string }[] {
  return Object.entries(record).map(([key, value]) => ({ key, value: String(value) }))
}

// ── Component ──

export function TargetingTab() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  const [industryDialogOpen, setIndustryDialogOpen] = useState(false)
  const [deleteIndustryId, setDeleteIndustryId] = useState<string | null>(null)
  const [icpDialogOpen, setIcpDialogOpen] = useState(false)
  const [editingIcp, setEditingIcp] = useState<ICP | null>(null)
  const [deleteIcpId, setDeleteIcpId] = useState<string | null>(null)

  // ── Queries ──

  const industriesQuery = useQuery({
    queryKey: ['industries', workspaceId],
    queryFn: () => industriesApi.list(workspaceId),
    enabled: !!workspaceId,
  })

  const icpsQuery = useQuery({
    queryKey: ['icps', workspaceId],
    queryFn: () => icpsApi.list(workspaceId),
    enabled: !!workspaceId,
  })

  // ── Industry form ──

  const industryForm = useForm<IndustryForm>({
    resolver: zodResolver(industrySchema),
    defaultValues: { name: '' },
  })

  const createIndustryMutation = useMutation({
    mutationFn: (data: IndustryForm) => industriesApi.create(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['industries', workspaceId] })
      toast.success('Industry added')
      setIndustryDialogOpen(false)
      industryForm.reset()
    },
    onError: () => toast.error('Failed to add industry'),
  })

  const deleteIndustryMutation = useMutation({
    mutationFn: (id: string) => industriesApi.destroy(workspaceId, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['industries', workspaceId] })
      toast.success('Industry removed')
      setDeleteIndustryId(null)
    },
    onError: () => toast.error('Failed to remove industry'),
  })

  // ── ICP form ──

  const icpForm = useForm<IcpForm>({
    resolver: zodResolver(icpSchema),
    defaultValues: { name: '', criteria: [] },
  })

  const { fields, append, remove } = useFieldArray({
    control: icpForm.control,
    name: 'criteria',
  })

  const openIcpDialog = (icp?: ICP) => {
    if (icp) {
      setEditingIcp(icp)
      icpForm.reset({
        name: icp.name,
        criteria: recordToPairs(icp.criteria as Record<string, unknown>),
      })
    } else {
      setEditingIcp(null)
      icpForm.reset({ name: '', criteria: [] })
    }
    setIcpDialogOpen(true)
  }

  const createIcpMutation = useMutation({
    mutationFn: (data: IcpForm) =>
      icpsApi.create(workspaceId, { name: data.name, criteria: criteriaToRecord(data.criteria) }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['icps', workspaceId] })
      toast.success('ICP created')
      setIcpDialogOpen(false)
      icpForm.reset({ name: '', criteria: [] })
    },
    onError: () => toast.error('Failed to create ICP'),
  })

  const updateIcpMutation = useMutation({
    mutationFn: ({ id, ...data }: IcpForm & { id: string }) =>
      icpsApi.update(workspaceId, id, { name: data.name, criteria: criteriaToRecord(data.criteria) }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['icps', workspaceId] })
      toast.success('ICP updated')
      setIcpDialogOpen(false)
      setEditingIcp(null)
      icpForm.reset({ name: '', criteria: [] })
    },
    onError: () => toast.error('Failed to update ICP'),
  })

  const deleteIcpMutation = useMutation({
    mutationFn: (id: string) => icpsApi.destroy(workspaceId, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['icps', workspaceId] })
      toast.success('ICP deleted')
      setDeleteIcpId(null)
    },
    onError: () => toast.error('Failed to delete ICP'),
  })

  const onIcpSubmit = (data: IcpForm) => {
    if (editingIcp) {
      updateIcpMutation.mutate({ ...data, id: editingIcp.id })
    } else {
      createIcpMutation.mutate(data)
    }
  }

  const industries = industriesQuery.data ?? []
  const icps = icpsQuery.data ?? []
  const isIcpPending = createIcpMutation.isPending || updateIcpMutation.isPending

  if (industriesQuery.isLoading || icpsQuery.isLoading) return <LoadingSpinner />

  return (
    <div className="space-y-6">
      {/* Industries */}
      <Card>
        <CardHeader className="flex flex-row items-center justify-between">
          <CardTitle>Industries</CardTitle>
          <Button size="sm" onClick={() => setIndustryDialogOpen(true)}>
            <Plus className="mr-2 h-4 w-4" /> Add Industry
          </Button>
        </CardHeader>
        <CardContent>
          {industries.length === 0 ? (
            <p className="text-sm text-muted-foreground">No industries added yet.</p>
          ) : (
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Name</TableHead>
                  <TableHead>Created</TableHead>
                  <TableHead></TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {industries.map((industry) => (
                  <TableRow key={industry.id}>
                    <TableCell className="font-medium">{industry.name}</TableCell>
                    <TableCell className="text-sm text-muted-foreground">{formatDate(industry.created_at)}</TableCell>
                    <TableCell>
                      <Button
                        variant="ghost"
                        size="icon"
                        className="h-8 w-8 hover:text-destructive"
                        onClick={() => setDeleteIndustryId(industry.id)}
                      >
                        <Trash2 className="h-4 w-4" />
                      </Button>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          )}
        </CardContent>
      </Card>

      {/* ICPs */}
      <Card>
        <CardHeader className="flex flex-row items-center justify-between">
          <CardTitle>Ideal Customer Profiles</CardTitle>
          <Button size="sm" onClick={() => openIcpDialog()}>
            <Plus className="mr-2 h-4 w-4" /> Add ICP
          </Button>
        </CardHeader>
        <CardContent>
          {icps.length === 0 ? (
            <p className="text-sm text-muted-foreground">No ICPs added yet.</p>
          ) : (
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Name</TableHead>
                  <TableHead>Criteria</TableHead>
                  <TableHead>Created</TableHead>
                  <TableHead></TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {icps.map((icp) => (
                  <TableRow key={icp.id}>
                    <TableCell className="font-medium">{icp.name}</TableCell>
                    <TableCell>
                      <Badge variant="secondary">
                        {Object.keys(icp.criteria).length} criteria
                      </Badge>
                    </TableCell>
                    <TableCell className="text-sm text-muted-foreground">{formatDate(icp.created_at)}</TableCell>
                    <TableCell>
                      <div className="flex gap-1">
                        <Button variant="ghost" size="icon" className="h-8 w-8" onClick={() => openIcpDialog(icp)}>
                          <Pencil className="h-4 w-4" />
                        </Button>
                        <Button
                          variant="ghost"
                          size="icon"
                          className="h-8 w-8 hover:text-destructive"
                          onClick={() => setDeleteIcpId(icp.id)}
                        >
                          <Trash2 className="h-4 w-4" />
                        </Button>
                      </div>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          )}
        </CardContent>
      </Card>

      {/* Add Industry Dialog */}
      <Dialog open={industryDialogOpen} onOpenChange={(open) => { setIndustryDialogOpen(open); if (!open) industryForm.reset() }}>
        <DialogContent>
          <DialogHeader><DialogTitle>Add Industry</DialogTitle></DialogHeader>
          <form onSubmit={industryForm.handleSubmit((d) => createIndustryMutation.mutate(d))} className="space-y-4">
            <div className="space-y-2">
              <Label>Name</Label>
              <Input placeholder="e.g. SaaS, Healthcare, Finance" {...industryForm.register('name')} />
              {industryForm.formState.errors.name && (
                <p className="text-sm text-destructive">{industryForm.formState.errors.name.message}</p>
              )}
            </div>
            <DialogFooter>
              <Button type="button" variant="outline" onClick={() => setIndustryDialogOpen(false)}>Cancel</Button>
              <Button type="submit" disabled={createIndustryMutation.isPending}>
                {createIndustryMutation.isPending ? 'Adding...' : 'Add Industry'}
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>

      {/* Add / Edit ICP Dialog */}
      <Dialog open={icpDialogOpen} onOpenChange={(open) => { setIcpDialogOpen(open); if (!open) { icpForm.reset({ name: '', criteria: [] }); setEditingIcp(null) } }}>
        <DialogContent className="max-w-lg">
          <DialogHeader>
            <DialogTitle>{editingIcp ? 'Edit ICP' : 'Add ICP'}</DialogTitle>
          </DialogHeader>
          <form onSubmit={icpForm.handleSubmit(onIcpSubmit)} className="space-y-4">
            <div className="space-y-2">
              <Label>Name</Label>
              <Input placeholder="e.g. Mid-Market VP" {...icpForm.register('name')} />
              {icpForm.formState.errors.name && (
                <p className="text-sm text-destructive">{icpForm.formState.errors.name.message}</p>
              )}
            </div>
            <div className="space-y-2">
              <Label>Criteria</Label>
              <div className="space-y-2">
                {fields.map((field, index) => (
                  <div key={field.id} className="flex gap-2 items-start">
                    <Input
                      placeholder="Key (e.g. Job Title)"
                      {...icpForm.register(`criteria.${index}.key`)}
                      className="flex-1"
                    />
                    <Input
                      placeholder="Value (e.g. VP of Marketing)"
                      {...icpForm.register(`criteria.${index}.value`)}
                      className="flex-1"
                    />
                    <Button
                      type="button"
                      variant="ghost"
                      size="icon"
                      className="h-9 w-9 shrink-0 hover:text-destructive"
                      onClick={() => remove(index)}
                    >
                      <Trash2 className="h-4 w-4" />
                    </Button>
                  </div>
                ))}
                <Button
                  type="button"
                  variant="outline"
                  size="sm"
                  onClick={() => append({ key: '', value: '' })}
                >
                  <Plus className="mr-2 h-3 w-3" /> Add Criterion
                </Button>
              </div>
            </div>
            <DialogFooter>
              <Button type="button" variant="outline" onClick={() => setIcpDialogOpen(false)}>Cancel</Button>
              <Button type="submit" disabled={isIcpPending}>
                {isIcpPending ? 'Saving...' : editingIcp ? 'Save Changes' : 'Create ICP'}
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>

      {/* Confirm delete industry */}
      <ConfirmDialog
        open={!!deleteIndustryId}
        onOpenChange={() => setDeleteIndustryId(null)}
        title="Remove Industry"
        description="Are you sure you want to remove this industry?"
        confirmLabel="Remove"
        onConfirm={() => deleteIndustryId && deleteIndustryMutation.mutate(deleteIndustryId)}
        loading={deleteIndustryMutation.isPending}
      />

      {/* Confirm delete ICP */}
      <ConfirmDialog
        open={!!deleteIcpId}
        onOpenChange={() => setDeleteIcpId(null)}
        title="Delete ICP"
        description="Are you sure you want to delete this ICP? This will remove it from any campaigns it is assigned to."
        confirmLabel="Delete"
        onConfirm={() => deleteIcpId && deleteIcpMutation.mutate(deleteIcpId)}
        loading={deleteIcpMutation.isPending}
      />
    </div>
  )
}
