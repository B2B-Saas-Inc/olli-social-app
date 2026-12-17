import { useRef, useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useForm, useFieldArray } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import toast from 'react-hot-toast'
import { Plus, Trash2, Pencil, Upload, Download } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { icpsApi, industriesApi } from '@/api/targeting'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Badge } from '@/components/ui/badge'
import { Textarea } from '@/components/ui/textarea'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter } from '@/components/ui/dialog'
import { formatDate } from '@/lib/utils'
import type { ICP, Industry } from '@/types'
import { RequireAdmin } from '@/components/shared/RequireAdmin'

// ── Schemas ──

const criterionSchema = z.object({
  key: z.string().min(1, 'Key is required'),
  value: z.string().min(1, 'Value is required'),
})

const industrySchema = z.object({
  name: z.string().min(1, 'Name is required').max(100),
  description: z.string().max(500).optional(),
  criteria: z.array(criterionSchema),
})
type IndustryForm = z.infer<typeof industrySchema>

const icpSchema = z.object({
  name: z.string().min(1, 'Name is required').max(100),
  description: z.string().max(500).optional(),
  criteria: z.array(criterionSchema),
})
type IcpForm = z.infer<typeof icpSchema>

// ── Helpers ──

function criteriaToRecord(pairs: { key: string; value: string }[]): Record<string, string> {
  return Object.fromEntries(pairs.map(({ key, value }) => [key, value]))
}

function recordToPairs(record: Record<string, unknown>): { key: string; value: string }[] {
  return Object.entries(record).map(([key, value]) => ({ key, value: String(value) }))
}

function downloadTemplate(filename: string) {
  const csv = [
    'name,description,key,value',
    'Example Name,Optional description,Job Title,VP of Marketing',
    'Example Name,Optional description,Company Size,50-200',
    'Another Name,,Seniority,Director',
  ].join('\n')
  const blob = new Blob([csv], { type: 'text/csv' })
  const url = URL.createObjectURL(blob)
  const a = document.createElement('a')
  a.href = url
  a.download = filename
  a.click()
  URL.revokeObjectURL(url)
}

// ── Criteria editor (shared) ──

function CriteriaEditor({
  fields,
  register,
  remove,
  append,
}: {
  fields: { id: string }[]
  register: (name: string) => object
  remove: (index: number) => void
  append: (value: { key: string; value: string }) => void
}) {
  return (
    <div className="space-y-2">
      {fields.map((field, index) => (
        <div key={field.id} className="flex gap-2 items-start">
          <Input
            placeholder="Key (e.g. Job Title)"
            {...(register(`criteria.${index}.key`) as object)}
            className="flex-1"
          />
          <Input
            placeholder="Value (e.g. VP of Marketing)"
            {...(register(`criteria.${index}.value`) as object)}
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
  )
}

// ── Component ──

export function TargetingTab() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  const industryFileRef = useRef<HTMLInputElement>(null)
  const icpFileRef = useRef<HTMLInputElement>(null)

  const [industryDialogOpen, setIndustryDialogOpen] = useState(false)
  const [editingIndustry, setEditingIndustry] = useState<Industry | null>(null)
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
    defaultValues: { name: '', description: '', criteria: [] },
  })

  const {
    fields: industryFields,
    append: appendIndustryCriterion,
    remove: removeIndustryCriterion,
  } = useFieldArray({ control: industryForm.control, name: 'criteria' })

  const openIndustryDialog = (industry?: Industry) => {
    if (industry) {
      setEditingIndustry(industry)
      industryForm.reset({
        name: industry.name,
        description: industry.description ?? '',
        criteria: recordToPairs(industry.criteria as Record<string, unknown>),
      })
    } else {
      setEditingIndustry(null)
      industryForm.reset({ name: '', description: '', criteria: [] })
    }
    setIndustryDialogOpen(true)
  }

  const createIndustryMutation = useMutation({
    mutationFn: (data: IndustryForm) =>
      industriesApi.create(workspaceId, {
        name: data.name,
        description: data.description || undefined,
        criteria: criteriaToRecord(data.criteria),
      }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['industries', workspaceId] })
      toast.success('Industry added')
      setIndustryDialogOpen(false)
      industryForm.reset({ name: '', description: '', criteria: [] })
    },
    onError: () => toast.error('Failed to add industry'),
  })

  const updateIndustryMutation = useMutation({
    mutationFn: ({ id, ...data }: IndustryForm & { id: string }) =>
      industriesApi.update(workspaceId, id, {
        name: data.name,
        description: data.description || undefined,
        criteria: criteriaToRecord(data.criteria),
      }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['industries', workspaceId] })
      toast.success('Industry updated')
      setIndustryDialogOpen(false)
      setEditingIndustry(null)
      industryForm.reset({ name: '', description: '', criteria: [] })
    },
    onError: () => toast.error('Failed to update industry'),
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

  const importIndustriesMutation = useMutation({
    mutationFn: (file: File) => industriesApi.import(workspaceId, file),
    onSuccess: (result) => {
      queryClient.invalidateQueries({ queryKey: ['industries', workspaceId] })
      if (result.errors.length > 0) {
        toast.error(`Imported ${result.imported}, ${result.errors.length} failed`)
      } else {
        toast.success(`${result.imported} industries imported`)
      }
    },
    onError: () => toast.error('Import failed'),
  })

  const onIndustrySubmit = (data: IndustryForm) => {
    if (editingIndustry) {
      updateIndustryMutation.mutate({ ...data, id: editingIndustry.id })
    } else {
      createIndustryMutation.mutate(data)
    }
  }

  // ── ICP form ──

  const icpForm = useForm<IcpForm>({
    resolver: zodResolver(icpSchema),
    defaultValues: { name: '', description: '', criteria: [] },
  })

  const {
    fields: icpFields,
    append: appendIcpCriterion,
    remove: removeIcpCriterion,
  } = useFieldArray({ control: icpForm.control, name: 'criteria' })

  const openIcpDialog = (icp?: ICP) => {
    if (icp) {
      setEditingIcp(icp)
      icpForm.reset({
        name: icp.name,
        description: icp.description ?? '',
        criteria: recordToPairs(icp.criteria as Record<string, unknown>),
      })
    } else {
      setEditingIcp(null)
      icpForm.reset({ name: '', description: '', criteria: [] })
    }
    setIcpDialogOpen(true)
  }

  const createIcpMutation = useMutation({
    mutationFn: (data: IcpForm) =>
      icpsApi.create(workspaceId, {
        name: data.name,
        description: data.description || undefined,
        criteria: criteriaToRecord(data.criteria),
      }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['icps', workspaceId] })
      toast.success('ICP created')
      setIcpDialogOpen(false)
      icpForm.reset({ name: '', description: '', criteria: [] })
    },
    onError: () => toast.error('Failed to create ICP'),
  })

  const updateIcpMutation = useMutation({
    mutationFn: ({ id, ...data }: IcpForm & { id: string }) =>
      icpsApi.update(workspaceId, id, {
        name: data.name,
        description: data.description || undefined,
        criteria: criteriaToRecord(data.criteria),
      }),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['icps', workspaceId] })
      toast.success('ICP updated')
      setIcpDialogOpen(false)
      setEditingIcp(null)
      icpForm.reset({ name: '', description: '', criteria: [] })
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

  const importIcpsMutation = useMutation({
    mutationFn: (file: File) => icpsApi.import(workspaceId, file),
    onSuccess: (result) => {
      queryClient.invalidateQueries({ queryKey: ['icps', workspaceId] })
      if (result.errors.length > 0) {
        toast.error(`Imported ${result.imported}, ${result.errors.length} failed`)
      } else {
        toast.success(`${result.imported} ICPs imported`)
      }
    },
    onError: () => toast.error('Import failed'),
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
  const isIndustryPending = createIndustryMutation.isPending || updateIndustryMutation.isPending
  const isIcpPending = createIcpMutation.isPending || updateIcpMutation.isPending

  if (industriesQuery.isLoading || icpsQuery.isLoading) return <LoadingSpinner />

  return (
    <div className="space-y-6">
      {/* ── Industries ── */}
      <Card>
        <CardHeader className="flex flex-row flex-wrap items-center justify-between gap-3">
          <CardTitle>Industries</CardTitle>
          <div className="flex flex-wrap gap-2">
            <Button size="sm" variant="outline" onClick={() => downloadTemplate('industries-template.csv')}>
              <Download className="mr-2 h-4 w-4" /> Template
            </Button>
            <RequireAdmin>
              <Button
                size="sm"
                variant="outline"
                disabled={importIndustriesMutation.isPending}
                onClick={() => industryFileRef.current?.click()}
              >
                <Upload className="mr-2 h-4 w-4" />
                {importIndustriesMutation.isPending ? 'Importing...' : 'Upload CSV'}
              </Button>
              <input
                ref={industryFileRef}
                type="file"
                accept=".csv"
                className="hidden"
                onChange={(e) => {
                  const file = e.target.files?.[0]
                  if (file) importIndustriesMutation.mutate(file)
                  e.target.value = ''
                }}
              />
              <Button size="sm" onClick={() => openIndustryDialog()}>
                <Plus className="mr-2 h-4 w-4" /> Add Industry
              </Button>
            </RequireAdmin>
          </div>
        </CardHeader>
        <CardContent>
          {industries.length === 0 ? (
            <p className="text-sm text-muted-foreground">No industries added yet.</p>
          ) : (
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Name</TableHead>
                  <TableHead>Description</TableHead>
                  <TableHead>Criteria</TableHead>
                  <TableHead>Created</TableHead>
                  <TableHead></TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {industries.map((industry) => (
                  <TableRow key={industry.id}>
                    <TableCell className="font-medium">{industry.name}</TableCell>
                    <TableCell className="text-sm text-muted-foreground max-w-xs truncate">
                      {industry.description || '—'}
                    </TableCell>
                    <TableCell>
                      {Object.keys(industry.criteria).length > 0 ? (
                        <Badge variant="secondary">{Object.keys(industry.criteria).length} criteria</Badge>
                      ) : (
                        <span className="text-sm text-muted-foreground">—</span>
                      )}
                    </TableCell>
                    <TableCell className="text-sm text-muted-foreground">{formatDate(industry.created_at)}</TableCell>
                    <TableCell>
                      <RequireAdmin>
                        <div className="flex gap-1">
                          <Button variant="ghost" size="icon" className="h-8 w-8" onClick={() => openIndustryDialog(industry)}>
                            <Pencil className="h-4 w-4" />
                          </Button>
                          <Button
                            variant="ghost"
                            size="icon"
                            className="h-8 w-8 hover:text-destructive"
                            onClick={() => setDeleteIndustryId(industry.id)}
                          >
                            <Trash2 className="h-4 w-4" />
                          </Button>
                        </div>
                      </RequireAdmin>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          )}
        </CardContent>
      </Card>

      {/* ── ICPs ── */}
      <Card>
        <CardHeader className="flex flex-row flex-wrap items-center justify-between gap-3">
          <CardTitle>Ideal Customer Profiles</CardTitle>
          <div className="flex flex-wrap gap-2">
            <Button size="sm" variant="outline" onClick={() => downloadTemplate('icps-template.csv')}>
              <Download className="mr-2 h-4 w-4" /> Template
            </Button>
            <RequireAdmin>
              <Button
                size="sm"
                variant="outline"
                disabled={importIcpsMutation.isPending}
                onClick={() => icpFileRef.current?.click()}
              >
                <Upload className="mr-2 h-4 w-4" />
                {importIcpsMutation.isPending ? 'Importing...' : 'Upload CSV'}
              </Button>
              <input
                ref={icpFileRef}
                type="file"
                accept=".csv"
                className="hidden"
                onChange={(e) => {
                  const file = e.target.files?.[0]
                  if (file) importIcpsMutation.mutate(file)
                  e.target.value = ''
                }}
              />
              <Button size="sm" onClick={() => openIcpDialog()}>
                <Plus className="mr-2 h-4 w-4" /> Add ICP
              </Button>
            </RequireAdmin>
          </div>
        </CardHeader>
        <CardContent>
          {icps.length === 0 ? (
            <p className="text-sm text-muted-foreground">No ICPs added yet.</p>
          ) : (
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Name</TableHead>
                  <TableHead>Description</TableHead>
                  <TableHead>Criteria</TableHead>
                  <TableHead>Created</TableHead>
                  <TableHead></TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {icps.map((icp) => (
                  <TableRow key={icp.id}>
                    <TableCell className="font-medium">{icp.name}</TableCell>
                    <TableCell className="text-sm text-muted-foreground max-w-xs truncate">
                      {icp.description || '—'}
                    </TableCell>
                    <TableCell>
                      {Object.keys(icp.criteria).length > 0 ? (
                        <Badge variant="secondary">{Object.keys(icp.criteria).length} criteria</Badge>
                      ) : (
                        <span className="text-sm text-muted-foreground">—</span>
                      )}
                    </TableCell>
                    <TableCell className="text-sm text-muted-foreground">{formatDate(icp.created_at)}</TableCell>
                    <TableCell>
                      <RequireAdmin>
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
                      </RequireAdmin>
                    </TableCell>
                  </TableRow>
                ))}
              </TableBody>
            </Table>
          )}
        </CardContent>
      </Card>

      {/* ── Industry Dialog ── */}
      <Dialog
        open={industryDialogOpen}
        onOpenChange={(open) => {
          setIndustryDialogOpen(open)
          if (!open) {
            industryForm.reset({ name: '', description: '', criteria: [] })
            setEditingIndustry(null)
          }
        }}
      >
        <DialogContent className="max-w-lg">
          <DialogHeader>
            <DialogTitle>{editingIndustry ? 'Edit Industry' : 'Add Industry'}</DialogTitle>
          </DialogHeader>
          <form onSubmit={industryForm.handleSubmit(onIndustrySubmit)} className="space-y-4">
            <div className="space-y-2">
              <Label>Name</Label>
              <Input placeholder="e.g. SaaS, Healthcare, Finance" {...industryForm.register('name')} />
              {industryForm.formState.errors.name && (
                <p className="text-sm text-destructive">{industryForm.formState.errors.name.message}</p>
              )}
            </div>
            <div className="space-y-2">
              <Label>Description <span className="text-muted-foreground">(optional)</span></Label>
              <Textarea
                placeholder="Brief description of this industry segment..."
                rows={2}
                {...industryForm.register('description')}
              />
            </div>
            <div className="space-y-2">
              <Label>Criteria <span className="text-muted-foreground">(optional)</span></Label>
              <CriteriaEditor
                fields={industryFields}
                register={industryForm.register as (name: string) => object}
                remove={removeIndustryCriterion}
                append={appendIndustryCriterion}
              />
            </div>
            <DialogFooter>
              <Button type="button" variant="outline" onClick={() => setIndustryDialogOpen(false)}>Cancel</Button>
              <Button type="submit" disabled={isIndustryPending}>
                {isIndustryPending ? 'Saving...' : editingIndustry ? 'Save Changes' : 'Add Industry'}
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>

      {/* ── ICP Dialog ── */}
      <Dialog
        open={icpDialogOpen}
        onOpenChange={(open) => {
          setIcpDialogOpen(open)
          if (!open) {
            icpForm.reset({ name: '', description: '', criteria: [] })
            setEditingIcp(null)
          }
        }}
      >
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
              <Label>Description <span className="text-muted-foreground">(optional)</span></Label>
              <Textarea
                placeholder="Brief description of this customer profile..."
                rows={2}
                {...icpForm.register('description')}
              />
            </div>
            <div className="space-y-2">
              <Label>Criteria <span className="text-muted-foreground">(optional)</span></Label>
              <CriteriaEditor
                fields={icpFields}
                register={icpForm.register as (name: string) => object}
                remove={removeIcpCriterion}
                append={appendIcpCriterion}
              />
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

      {/* ── Confirm deletes ── */}
      <ConfirmDialog
        open={!!deleteIndustryId}
        onOpenChange={() => setDeleteIndustryId(null)}
        title="Remove Industry"
        description="Are you sure you want to remove this industry?"
        confirmLabel="Remove"
        onConfirm={() => deleteIndustryId && deleteIndustryMutation.mutate(deleteIndustryId)}
        loading={deleteIndustryMutation.isPending}
      />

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
