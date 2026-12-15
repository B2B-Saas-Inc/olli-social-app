import { useState, useRef, useCallback } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import toast from 'react-hot-toast'
import { FolderOpen, Upload, Link as LinkIcon, Trash2, Layers, X } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { usePagination } from '@/hooks/usePagination'
import { assetsApi } from '@/api/assets'
import { PageHeader } from '@/components/shared/PageHeader'
import { EmptyState } from '@/components/shared/EmptyState'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Pagination } from '@/components/shared/Pagination'
import { SearchInput } from '@/components/shared/SearchInput'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { AssetThumb } from '@/components/library/AssetThumb'
import { AssetDetailsDialog } from '@/components/library/AssetDetailsDialog'
import { MergeSizesDialog } from '@/components/library/MergeSizesDialog'
import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import { Badge } from '@/components/ui/badge'
import { Tabs, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter } from '@/components/ui/dialog'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { formatDate } from '@/lib/utils'
import type { Asset, AssetFilters, CreateAssetInput } from '@/types'

const assetSchema = z.object({
  name: z.string().min(1, 'Name is required'),
  asset_type: z.string().min(1, 'Type is required'),
  url: z.string().optional(),
})

type AssetForm = z.infer<typeof assetSchema>

const typeFilters = ['all', 'image', 'video', 'link', 'quote', 'document']

const acceptByType: Record<string, string> = {
  image: 'image/*',
  video: 'video/*',
  document: '.pdf,.doc,.docx,.txt,.csv,.xlsx,.pptx',
}

export default function LibraryPage() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  const { page, goToPage, paginationParams } = usePagination()
  const [typeFilter, setTypeFilter] = useState('all')
  const [search, setSearch] = useState('')
  const [uploadOpen, setUploadOpen] = useState(false)
  const [deleteId, setDeleteId] = useState<string | null>(null)
  const [uploadMode, setUploadMode] = useState<'file' | 'url'>('file')
  const fileInputRef = useRef<HTMLInputElement>(null)
  const [selectedFile, setSelectedFile] = useState<File | null>(null)
  const [detailsAsset, setDetailsAsset] = useState<Asset | null>(null)
  // Videos picked to merge into one asset with several sizes.
  const [selecting, setSelecting] = useState(false)
  const [picked, setPicked] = useState<Asset[]>([])
  const [mergeOpen, setMergeOpen] = useState(false)
  const stopSelecting = () => {
    setSelecting(false)
    setPicked([])
  }
  const togglePicked = (asset: Asset) =>
    setPicked((current) => current.some((item) => item.id === asset.id) ? current.filter((item) => item.id !== asset.id) : [...current, asset])

  const filters: AssetFilters = {
    ...paginationParams,
    ...(typeFilter !== 'all' && { asset_type: typeFilter }),
    ...(search && { search }),
  }

  const query = useQuery({
    queryKey: ['assets', workspaceId, filters],
    queryFn: () => assetsApi.list(workspaceId, filters),
    enabled: !!workspaceId,
  })

  const form = useForm<AssetForm>({ resolver: zodResolver(assetSchema) })

  // A narrower list can end before the current page, so a new filter starts at page 1.
  const changeType = (value: string) => {
    setTypeFilter(value)
    goToPage(1)
  }
  // Stable: SearchInput calls this again whenever it changes.
  const changeSearch = useCallback((value: string) => {
    setSearch(value)
    goToPage(1)
  }, [goToPage])
  const filtered = typeFilter !== 'all' || search !== ''

  const createMutation = useMutation({
    mutationFn: (data: AssetForm) => assetsApi.create(workspaceId, data as CreateAssetInput),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['assets', workspaceId] })
      toast.success('Asset added!')
      closeDialog()
    },
    onError: () => toast.error('Failed to add asset'),
  })

  const createFileMutation = useMutation({
    mutationFn: (formData: FormData) => assetsApi.createWithFile(workspaceId, formData),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['assets', workspaceId] })
      toast.success('Asset uploaded!')
      closeDialog()
    },
    onError: () => toast.error('Failed to upload asset'),
  })

  const deleteMutation = useMutation({
    mutationFn: (id: string) => assetsApi.destroy(workspaceId, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['assets', workspaceId] })
      toast.success('Asset deleted')
      setDeleteId(null)
    },
  })

  function closeDialog() {
    setUploadOpen(false)
    form.reset()
    setSelectedFile(null)
    setUploadMode('file')
  }

  const handleSubmit = form.handleSubmit((data) => {
    if (uploadMode === 'file') {
      if (!selectedFile) {
        toast.error('Please select a file')
        return
      }
      const formData = new FormData()
      formData.append('asset[name]', data.name)
      formData.append('asset[asset_type]', data.asset_type)
      formData.append('asset[file]', selectedFile)
      createFileMutation.mutate(formData)
    } else {
      if (!data.url) {
        toast.error('URL is required')
        return
      }
      createMutation.mutate(data)
    }
  })

  const assets = query.data?.assets || []

  return (
    <div>
      <PageHeader
        title="Asset Library"
        description="Manage your media assets, links, and content"
        action={
          <div className="flex gap-2">
            {selecting ? (
              <Button variant="outline" onClick={stopSelecting}>
                <X className="mr-2 h-4 w-4" /> Cancel
              </Button>
            ) : (
              <Button variant="outline" onClick={() => { setSelecting(true); changeType('video') }}>
                <Layers className="mr-2 h-4 w-4" /> Merge video sizes
              </Button>
            )}
            <Button onClick={() => setUploadOpen(true)}>
              <Upload className="mr-2 h-4 w-4" /> Upload Asset
            </Button>
          </div>
        }
      />

      {selecting && (
        <div className="mb-4 flex flex-wrap items-center justify-between gap-3 rounded-md border bg-muted/40 px-4 py-3" role="status">
          <p className="text-sm">
            {picked.length === 0
              ? 'Pick the videos that are the same content in different shapes, such as 16:9, 1:1 and 9:16.'
              : `${picked.length} video${picked.length === 1 ? '' : 's'} picked.`}
          </p>
          <Button size="sm" disabled={picked.length < 2} onClick={() => setMergeOpen(true)}>
            Merge {picked.length >= 2 ? picked.length : ''} videos
          </Button>
        </div>
      )}

      <div className="flex flex-wrap items-center gap-4 mb-6">
        <SearchInput onSearch={changeSearch} placeholder="Search assets..." className="w-64" />
        <Tabs value={typeFilter} onValueChange={changeType}>
          <TabsList>
            {typeFilters.map((t) => (
              <TabsTrigger key={t} value={t} className="capitalize">{t}</TabsTrigger>
            ))}
          </TabsList>
        </Tabs>
      </div>

      {query.isLoading ? (
        <LoadingSpinner />
      ) : assets.length === 0 ? (
        <EmptyState
          icon={FolderOpen}
          title={filtered ? 'No matching assets' : 'No assets yet'}
          description={filtered ? 'Try another search or type.' : 'Upload images, videos, links, and other content to your library.'}
          actionLabel="Upload Asset"
          onAction={() => setUploadOpen(true)}
        />
      ) : (
        <>
          <div className="grid gap-4 sm:grid-cols-2 md:grid-cols-3 lg:grid-cols-4">
            {assets.map((asset) => {
              const pickable = selecting && asset.asset_type === 'video' && !!asset.file_url
              const isPicked = picked.some((item) => item.id === asset.id)
              const open = () => (selecting ? pickable && togglePicked(asset) : setDetailsAsset(asset))
              return (
                <Card
                  key={asset.id}
                  className={`group relative overflow-hidden ${isPicked ? 'ring-2 ring-primary' : ''} ${selecting && !pickable ? 'opacity-50' : 'cursor-pointer'}`}
                >
                  <CardContent className="p-4">
                    <button
                      type="button"
                      className="mb-3 block w-full rounded-lg text-left focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
                      onClick={open}
                      disabled={selecting && !pickable}
                      aria-pressed={selecting ? isPicked : undefined}
                      aria-label={selecting ? `Pick ${asset.name}` : `Open ${asset.name}`}
                    >
                      <AssetThumb asset={asset} className="h-32 w-full" />
                    </button>
                    <h3 className="text-sm font-medium truncate">{asset.name}</h3>
                    <div className="flex items-center justify-between mt-2">
                      <Badge variant="secondary" className="text-xs capitalize">{asset.asset_type}</Badge>
                      <span className="text-xs text-muted-foreground">{formatDate(asset.created_at)}</span>
                    </div>
                    {asset.file_size_mb && (
                      <p className="text-xs text-muted-foreground mt-1">{asset.file_size_mb.toFixed(1)} MB</p>
                    )}
                    {!selecting && (
                      <Button
                        variant="ghost"
                        size="icon"
                        aria-label={`Delete ${asset.name}`}
                        className="absolute top-2 left-2 h-8 w-8 bg-background/80 opacity-0 group-hover:opacity-100 focus-visible:opacity-100 transition-opacity hover:text-destructive"
                        onClick={(e) => { e.stopPropagation(); setDeleteId(asset.id) }}
                      >
                        <Trash2 className="h-4 w-4" />
                      </Button>
                    )}
                  </CardContent>
                </Card>
              )
            })}
          </div>
          <Pagination meta={query.data?.meta} page={page} onPageChange={goToPage} />
        </>
      )}

      {/* Upload Dialog */}
      <Dialog open={uploadOpen} onOpenChange={(open) => { if (!open) closeDialog(); else setUploadOpen(true) }}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>Add Asset</DialogTitle>
          </DialogHeader>
          <form onSubmit={handleSubmit} className="space-y-4">
            {/* Mode toggle */}
            <div className="flex rounded-md border p-1 gap-1">
              <Button
                type="button"
                variant={uploadMode === 'file' ? 'default' : 'ghost'}
                size="sm"
                className="flex-1"
                onClick={() => setUploadMode('file')}
              >
                <Upload className="mr-2 h-4 w-4" /> Upload File
              </Button>
              <Button
                type="button"
                variant={uploadMode === 'url' ? 'default' : 'ghost'}
                size="sm"
                className="flex-1"
                onClick={() => setUploadMode('url')}
              >
                <LinkIcon className="mr-2 h-4 w-4" /> Enter URL
              </Button>
            </div>

            <div className="space-y-2">
              <Label>Name</Label>
              <Input placeholder="Asset name" {...form.register('name')} />
              {form.formState.errors.name && (
                <p className="text-sm text-destructive">{form.formState.errors.name.message}</p>
              )}
            </div>

            <div className="space-y-2">
              <Label>Type</Label>
              <Select onValueChange={(v) => form.setValue('asset_type', v)}>
                <SelectTrigger><SelectValue placeholder="Select type" /></SelectTrigger>
                <SelectContent>
                  <SelectItem value="image">Image</SelectItem>
                  <SelectItem value="video">Video</SelectItem>
                  <SelectItem value="link">Link</SelectItem>
                  <SelectItem value="quote">Quote</SelectItem>
                  <SelectItem value="document">Document</SelectItem>
                </SelectContent>
              </Select>
              {form.formState.errors.asset_type && (
                <p className="text-sm text-destructive">{form.formState.errors.asset_type.message}</p>
              )}
            </div>

            {uploadMode === 'file' ? (
              <div className="space-y-2">
                <Label>File</Label>
                <div
                  className="flex flex-col items-center justify-center rounded-lg border-2 border-dashed border-muted-foreground/25 px-6 py-8 cursor-pointer hover:border-muted-foreground/50 transition-colors"
                  onClick={() => fileInputRef.current?.click()}
                >
                  {selectedFile ? (
                    <div className="text-center">
                      <p className="text-sm font-medium">{selectedFile.name}</p>
                      <p className="text-xs text-muted-foreground mt-1">
                        {(selectedFile.size / 1_048_576).toFixed(2)} MB
                      </p>
                    </div>
                  ) : (
                    <div className="text-center">
                      <Upload className="mx-auto h-8 w-8 text-muted-foreground mb-2" />
                      <p className="text-sm text-muted-foreground">Click to choose a file</p>
                    </div>
                  )}
                </div>
                <input
                  ref={fileInputRef}
                  type="file"
                  className="hidden"
                  accept={acceptByType[form.watch('asset_type')] ?? '*/*'}
                  onChange={(e) => setSelectedFile(e.target.files?.[0] ?? null)}
                />
              </div>
            ) : (
              <div className="space-y-2">
                <Label>URL</Label>
                <Input placeholder="https://..." {...form.register('url')} />
                {form.formState.errors.url && (
                  <p className="text-sm text-destructive">{form.formState.errors.url.message}</p>
                )}
              </div>
            )}

            <DialogFooter>
              <Button type="button" variant="outline" onClick={closeDialog}>
                Cancel
              </Button>
              <Button type="submit" disabled={createMutation.isPending || createFileMutation.isPending}>
                {createMutation.isPending || createFileMutation.isPending ? 'Saving...' : 'Add Asset'}
              </Button>
            </DialogFooter>
          </form>
        </DialogContent>
      </Dialog>

      <AssetDetailsDialog workspaceId={workspaceId} asset={detailsAsset} onOpenChange={(open) => !open && setDetailsAsset(null)} />

      <MergeSizesDialog
        workspaceId={workspaceId}
        videos={picked}
        open={mergeOpen}
        onOpenChange={setMergeOpen}
        onMerged={() => {
          setMergeOpen(false)
          stopSelecting()
        }}
      />

      <ConfirmDialog
        open={!!deleteId}
        onOpenChange={() => setDeleteId(null)}
        title="Delete Asset"
        description="Are you sure you want to delete this asset? This action cannot be undone."
        confirmLabel="Delete"
        onConfirm={() => deleteId && deleteMutation.mutate(deleteId)}
        loading={deleteMutation.isPending}
      />
    </div>
  )
}
