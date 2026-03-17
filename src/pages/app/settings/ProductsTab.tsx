import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { Plus, Pencil, Trash2, X, UserPlus, Users } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { productsApi } from '@/api/products'
import { workspacesApi } from '@/api/workspaces'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { Badge } from '@/components/ui/badge'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter } from '@/components/ui/dialog'
import { getInitials } from '@/lib/utils'
import type { Product, CreateProductInput } from '@/types'
import { RequireAdmin } from '@/components/shared/RequireAdmin'

interface MetadataEntry {
  key: string
  value: string
}

function metadataToEntries(metadata?: Record<string, string>): MetadataEntry[] {
  if (!metadata) return []
  return Object.entries(metadata).map(([key, value]) => ({ key, value }))
}

function entriesToMetadata(entries: MetadataEntry[]): Record<string, string> {
  return entries.reduce<Record<string, string>>((acc, { key, value }) => {
    if (key.trim()) acc[key.trim()] = value
    return acc
  }, {})
}

interface ProductFormProps {
  initial?: Partial<Product>
  onSubmit: (data: CreateProductInput) => void
  loading: boolean
  onCancel: () => void
}

function ProductForm({ initial, onSubmit, loading, onCancel }: ProductFormProps) {
  const [name, setName] = useState(initial?.name || '')
  const [description, setDescription] = useState(initial?.description || '')
  const [metadataEntries, setMetadataEntries] = useState<MetadataEntry[]>(
    metadataToEntries(initial?.metadata)
  )

  const addEntry = () => setMetadataEntries((prev) => [...prev, { key: '', value: '' }])
  const removeEntry = (i: number) => setMetadataEntries((prev) => prev.filter((_, idx) => idx !== i))
  const updateEntry = (i: number, field: 'key' | 'value', val: string) =>
    setMetadataEntries((prev) => prev.map((e, idx) => (idx === i ? { ...e, [field]: val } : e)))

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault()
    if (!name.trim()) return
    onSubmit({ name: name.trim(), description: description.trim() || undefined, metadata: entriesToMetadata(metadataEntries) })
  }

  return (
    <form onSubmit={handleSubmit} className="space-y-4">
      <div className="space-y-2">
        <Label>Name <span className="text-destructive">*</span></Label>
        <Input value={name} onChange={(e) => setName(e.target.value)} placeholder="Product name" />
      </div>
      <div className="space-y-2">
        <Label>Description</Label>
        <Textarea value={description} onChange={(e) => setDescription(e.target.value)} placeholder="Brief product description" rows={3} />
      </div>
      <div className="space-y-2">
        <div className="flex items-center justify-between">
          <Label>Metadata</Label>
          <Button type="button" variant="ghost" size="sm" onClick={addEntry}>
            <Plus className="h-3 w-3 mr-1" /> Add Field
          </Button>
        </div>
        <div className="space-y-2">
          {metadataEntries.map((entry, i) => (
            <div key={i} className="flex gap-2 items-center">
              <Input
                placeholder="Key"
                value={entry.key}
                onChange={(e) => updateEntry(i, 'key', e.target.value)}
                className="flex-1"
              />
              <Input
                placeholder="Value"
                value={entry.value}
                onChange={(e) => updateEntry(i, 'value', e.target.value)}
                className="flex-1"
              />
              <Button type="button" variant="ghost" size="icon" className="h-8 w-8 shrink-0" onClick={() => removeEntry(i)}>
                <X className="h-4 w-4" />
              </Button>
            </div>
          ))}
        </div>
      </div>
      <DialogFooter>
        <Button type="button" variant="outline" onClick={onCancel}>Cancel</Button>
        <Button type="submit" disabled={loading || !name.trim()}>
          {loading ? 'Saving...' : 'Save Product'}
        </Button>
      </DialogFooter>
    </form>
  )
}

interface ProductMembersDialogProps {
  product: Product
  workspaceId: string
  open: boolean
  onClose: () => void
}

function ProductMembersDialog({ product, workspaceId, open, onClose }: ProductMembersDialogProps) {
  const queryClient = useQueryClient()
  const [addUserId, setAddUserId] = useState('')
  const [removeMembershipId, setRemoveMembershipId] = useState<string | null>(null)

  const membersQuery = useQuery({
    queryKey: ['product_memberships', workspaceId, product.id],
    queryFn: () => productsApi.listMembers(workspaceId, product.id),
    enabled: open,
  })

  const workspaceMembersQuery = useQuery({
    queryKey: ['memberships', workspaceId],
    queryFn: () => workspacesApi.listMemberships(workspaceId),
    enabled: open,
  })

  const addMutation = useMutation({
    mutationFn: (userId: string) => productsApi.addMember(workspaceId, product.id, userId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['product_memberships', workspaceId, product.id] })
      toast.success('Member added!')
      setAddUserId('')
    },
    onError: () => toast.error('Failed to add member'),
  })

  const removeMutation = useMutation({
    mutationFn: (membershipId: string) => productsApi.removeMember(workspaceId, product.id, membershipId),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['product_memberships', workspaceId, product.id] })
      toast.success('Member removed')
      setRemoveMembershipId(null)
    },
    onError: () => toast.error('Failed to remove member'),
  })

  const productMembers = membersQuery.data || []
  const productMemberUserIds = new Set(productMembers.map((m) => m.user?.id).filter(Boolean))
  const availableMembers = (workspaceMembersQuery.data || []).filter(
    (m) => m.user?.id && !productMemberUserIds.has(m.user.id)
  )

  return (
    <>
      <Dialog open={open} onOpenChange={onClose}>
        <DialogContent className="sm:max-w-md">
          <DialogHeader>
            <DialogTitle>Members — {product.name}</DialogTitle>
          </DialogHeader>

          {membersQuery.isLoading ? (
            <LoadingSpinner />
          ) : (
            <div className="space-y-4">
              {/* Add member */}
              {availableMembers.length > 0 && (
                <div className="flex gap-2">
                  <Select value={addUserId} onValueChange={setAddUserId}>
                    <SelectTrigger className="flex-1">
                      <SelectValue placeholder="Add a workspace member..." />
                    </SelectTrigger>
                    <SelectContent>
                      {availableMembers.map((m) => (
                        <SelectItem key={m.id} value={m.user?.id || m.id}>
                          {m.user?.display_name || m.user?.email || 'Unknown'}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                  <Button
                    size="icon"
                    disabled={!addUserId || addMutation.isPending}
                    onClick={() => addUserId && addMutation.mutate(addUserId)}
                  >
                    <UserPlus className="h-4 w-4" />
                  </Button>
                </div>
              )}

              {/* Current members */}
              {productMembers.length === 0 ? (
                <p className="text-sm text-muted-foreground text-center py-4">No members assigned yet.</p>
              ) : (
                <div className="space-y-2">
                  {productMembers.map((membership) => (
                    <div key={membership.id} className="flex items-center justify-between">
                      <div className="flex items-center gap-2">
                        <Avatar className="h-7 w-7">
                          <AvatarImage src={membership.user?.photo_url || undefined} />
                          <AvatarFallback className="text-xs">
                            {getInitials(membership.user?.display_name || membership.user?.email)}
                          </AvatarFallback>
                        </Avatar>
                        <div>
                          <p className="text-sm font-medium">{membership.user?.display_name || 'User'}</p>
                          <p className="text-xs text-muted-foreground">{membership.user?.email}</p>
                        </div>
                      </div>
                      <Button
                        variant="ghost"
                        size="icon"
                        className="h-7 w-7 hover:text-destructive"
                        onClick={() => setRemoveMembershipId(membership.id)}
                      >
                        <X className="h-3.5 w-3.5" />
                      </Button>
                    </div>
                  ))}
                </div>
              )}
            </div>
          )}
        </DialogContent>
      </Dialog>

      <ConfirmDialog
        open={!!removeMembershipId}
        onOpenChange={() => setRemoveMembershipId(null)}
        title="Remove Member"
        description="Remove this member from the product?"
        confirmLabel="Remove"
        onConfirm={() => removeMembershipId && removeMutation.mutate(removeMembershipId)}
        loading={removeMutation.isPending}
      />
    </>
  )
}

export function ProductsTab() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const [createOpen, setCreateOpen] = useState(false)
  const [editProduct, setEditProduct] = useState<Product | null>(null)
  const [deleteId, setDeleteId] = useState<string | null>(null)
  const [membersProduct, setMembersProduct] = useState<Product | null>(null)

  const query = useQuery({
    queryKey: ['products', workspaceId],
    queryFn: () => productsApi.list(workspaceId),
    enabled: !!workspaceId,
  })

  const createMutation = useMutation({
    mutationFn: (data: CreateProductInput) => productsApi.create(workspaceId, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['products', workspaceId] })
      toast.success('Product created!')
      setCreateOpen(false)
    },
    onError: () => toast.error('Failed to create product'),
  })

  const updateMutation = useMutation({
    mutationFn: ({ id, data }: { id: string; data: Partial<CreateProductInput> }) =>
      productsApi.update(workspaceId, id, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['products', workspaceId] })
      toast.success('Product updated!')
      setEditProduct(null)
    },
    onError: () => toast.error('Failed to update product'),
  })

  const deleteMutation = useMutation({
    mutationFn: (id: string) => productsApi.destroy(workspaceId, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['products', workspaceId] })
      toast.success('Product deleted')
      setDeleteId(null)
    },
    onError: () => toast.error('Failed to delete product'),
  })

  const products = query.data?.products || []

  if (query.isLoading) return <LoadingSpinner />

  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between">
        <div>
          <h3 className="text-lg font-semibold">Products</h3>
          <p className="text-sm text-muted-foreground">Manage products and assign team members.</p>
        </div>
        <RequireAdmin>
          <Button onClick={() => setCreateOpen(true)}>
            <Plus className="mr-2 h-4 w-4" /> New Product
          </Button>
        </RequireAdmin>
      </div>

      {products.length === 0 ? (
        <Card>
          <CardContent className="flex flex-col items-center justify-center py-12 text-center">
            <p className="text-muted-foreground mb-4">No products yet. Create your first product to link it to campaigns.</p>
            <RequireAdmin>
              <Button onClick={() => setCreateOpen(true)}>
                <Plus className="mr-2 h-4 w-4" /> Create Product
              </Button>
            </RequireAdmin>
          </CardContent>
        </Card>
      ) : (
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3">
          {products.map((product) => (
            <Card key={product.id}>
              <CardContent className="p-4">
                <div className="flex items-start justify-between gap-2 mb-2">
                  <div className="min-w-0">
                    <p className="font-medium truncate">{product.name}</p>
                    {product.description && (
                      <p className="text-sm text-muted-foreground mt-1 line-clamp-2">{product.description}</p>
                    )}
                  </div>
                  <div className="flex gap-1 shrink-0">
                    <Button variant="ghost" size="icon" className="h-7 w-7" title="Manage members" onClick={() => setMembersProduct(product)}>
                      <Users className="h-3.5 w-3.5" />
                    </Button>
                    <RequireAdmin>
                      <Button variant="ghost" size="icon" className="h-7 w-7" onClick={() => setEditProduct(product)}>
                        <Pencil className="h-3.5 w-3.5" />
                      </Button>
                    </RequireAdmin>
                    <RequireAdmin>
                      <Button variant="ghost" size="icon" className="h-7 w-7 hover:text-destructive" onClick={() => setDeleteId(product.id)}>
                        <Trash2 className="h-3.5 w-3.5" />
                      </Button>
                    </RequireAdmin>
                  </div>
                </div>
                {product.metadata && Object.keys(product.metadata).length > 0 && (
                  <div className="flex flex-wrap gap-1 mt-2">
                    {Object.entries(product.metadata).map(([key, value]) => (
                      <Badge key={key} variant="secondary" className="text-xs">
                        {key}: {value}
                      </Badge>
                    ))}
                  </div>
                )}
              </CardContent>
            </Card>
          ))}
        </div>
      )}

      {/* Create Dialog */}
      <Dialog open={createOpen} onOpenChange={setCreateOpen}>
        <DialogContent className="sm:max-w-lg">
          <DialogHeader><DialogTitle>New Product</DialogTitle></DialogHeader>
          <ProductForm
            onSubmit={(data) => createMutation.mutate(data)}
            loading={createMutation.isPending}
            onCancel={() => setCreateOpen(false)}
          />
        </DialogContent>
      </Dialog>

      {/* Edit Dialog */}
      <Dialog open={!!editProduct} onOpenChange={() => setEditProduct(null)}>
        <DialogContent className="sm:max-w-lg">
          <DialogHeader><DialogTitle>Edit Product</DialogTitle></DialogHeader>
          {editProduct && (
            <ProductForm
              initial={editProduct}
              onSubmit={(data) => updateMutation.mutate({ id: editProduct.id, data })}
              loading={updateMutation.isPending}
              onCancel={() => setEditProduct(null)}
            />
          )}
        </DialogContent>
      </Dialog>

      {/* Members Dialog */}
      {membersProduct && (
        <ProductMembersDialog
          product={membersProduct}
          workspaceId={workspaceId}
          open={!!membersProduct}
          onClose={() => setMembersProduct(null)}
        />
      )}

      <ConfirmDialog
        open={!!deleteId}
        onOpenChange={() => setDeleteId(null)}
        title="Delete Product"
        description="This will remove the product and unlink it from any campaigns."
        confirmLabel="Delete"
        onConfirm={() => deleteId && deleteMutation.mutate(deleteId)}
        loading={deleteMutation.isPending}
      />
    </div>
  )
}
