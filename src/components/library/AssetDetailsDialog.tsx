import { useRef } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { ExternalLink, ImageUp, RotateCcw, Star, Unlink } from 'lucide-react'
import { assetsApi } from '@/api/assets'
import { AssetThumb } from '@/components/library/AssetThumb'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { formatBytes, formatDuration } from '@/lib/composer'
import { sizeLabel } from '@/lib/mediaSizes'
import { formatDate } from '@/lib/utils'
import { apiErrorMessage } from '@/utils/apiError'
import type { Asset } from '@/types'

const COVER_TYPES = ['image/jpeg', 'image/png', 'image/webp']
const MAX_COVER_BYTES = 5 * 1024 * 1024

interface Props {
  workspaceId: string
  asset: Asset | null
  onOpenChange: (open: boolean) => void
}

function previewNote(asset: Asset): string | null {
  if (asset.thumbnail_kind === 'cover') return 'Showing the cover you uploaded.'
  if (asset.preview_status === 'pending') return asset.asset_type === 'video' ? 'Reading the first frame...' : 'Fetching the page’s preview image...'
  if (asset.asset_type === 'video') {
    if (asset.thumbnail_kind === 'first_frame') return 'Showing the first frame.'
    if (asset.preview_status === 'failed') return 'The first frame could not be read. You can upload a cover instead.'
  }
  if (asset.asset_type === 'link') {
    if (asset.thumbnail_kind === 'og_image') return 'Showing the page’s preview image.'
    if (asset.preview_status === 'none') return 'The page has no preview image. You can upload a cover instead.'
    if (asset.preview_status === 'failed') return 'The page’s preview image could not be read.'
  }
  return null
}

/** One Library file: its preview, cover, and for a merged video each of its sizes. */
export function AssetDetailsDialog({ workspaceId, asset: listed, onOpenChange }: Props) {
  const queryClient = useQueryClient()
  const coverInput = useRef<HTMLInputElement>(null)

  // The listed copy shows at once; this keeps it current while a preview is made.
  const query = useQuery({
    queryKey: ['asset', workspaceId, listed?.id],
    queryFn: () => assetsApi.get(workspaceId, listed!.id),
    enabled: !!listed,
    initialData: listed ?? undefined,
    // About two minutes; a preview still pending then is left to the backfill.
    refetchInterval: (q) => (q.state.data?.preview_status === 'pending' && q.state.dataUpdateCount < 40 ? 3000 : false),
  })
  const asset = query.data ?? listed

  const refresh = (next: Asset) => {
    queryClient.setQueryData(['asset', workspaceId, next.id], next)
    queryClient.invalidateQueries({ queryKey: ['assets', workspaceId] })
  }

  const cover = useMutation({
    mutationFn: (file: File | null) => assetsApi.setCover(workspaceId, asset!.id, file),
    onSuccess: (next, file) => {
      refresh(next)
      toast.success(file ? 'Cover saved.' : 'Cover removed.')
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'The cover was not saved.')),
  })

  const sizes = useMutation({
    mutationFn: ({ action, sizeId }: { action: 'split' | 'main'; sizeId: string }) =>
      action === 'split'
        ? assetsApi.splitSize(workspaceId, asset!.id, sizeId)
        : assetsApi.makeMainSize(workspaceId, asset!.id, sizeId),
    onSuccess: (next, { action }) => {
      refresh(next)
      if (action === 'main') queryClient.setQueryData(['asset', workspaceId, listed?.id], next)
      toast.success(action === 'split' ? `That size is its own ${asset?.asset_type === 'image' ? 'image' : 'video'} again.` : 'Main size changed.')
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'The sizes were not changed.')),
  })

  const pickCover = (file: File | undefined) => {
    if (!file) return
    if (!COVER_TYPES.includes(file.type) || file.size > MAX_COVER_BYTES) {
      toast.error('Choose a JPEG, PNG or WebP image up to 5 MB.')
      return
    }
    cover.mutate(file)
  }

  if (!asset) return null
  const canHaveCover = asset.asset_type === 'video' || asset.asset_type === 'link'
  const renditions = asset.renditions ?? []
  const note = previewNote(asset)
  const facts = [
    asset.width && asset.height ? sizeLabel({ id: asset.id, width: asset.width, height: asset.height }) : null,
    asset.duration ? formatDuration(asset.duration) : null,
    asset.file_size_bytes ? formatBytes(asset.file_size_bytes) : null,
    `Added ${formatDate(asset.created_at)}`,
  ].filter(Boolean).join(' · ')

  return (
    <Dialog open={!!listed} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-xl">
        <DialogHeader>
          <DialogTitle className="truncate pr-6">{asset.name}</DialogTitle>
          <DialogDescription>{facts}</DialogDescription>
        </DialogHeader>

        <div className="space-y-2">
          {asset.asset_type === 'video' && asset.file_url ? (
            <video
              src={asset.file_url}
              poster={asset.thumbnail_url ?? undefined}
              controls
              preload="metadata"
              className="max-h-72 w-full rounded-lg bg-surface-backdrop object-contain"
            />
          ) : (
            <AssetThumb asset={asset} className="h-56 w-full" />
          )}
          {asset.asset_type === 'link' && asset.url && (
            <a href={asset.url} target="_blank" rel="noopener noreferrer" className="inline-flex max-w-full items-center gap-1 text-sm text-primary underline">
              <span className="truncate">{asset.url}</span> <ExternalLink className="h-3.5 w-3.5 shrink-0" aria-hidden="true" />
            </a>
          )}
        </div>

        {canHaveCover && (
          <section className="space-y-2 border-t pt-3" aria-labelledby="cover-heading">
            <h3 id="cover-heading" className="text-sm font-medium">Cover</h3>
            {note && <p className="text-xs text-muted-foreground" role="status">{note}</p>}
            <input
              ref={coverInput}
              type="file"
              accept={COVER_TYPES.join(',')}
              className="sr-only"
              tabIndex={-1}
              aria-label="Cover image"
              onChange={(event) => {
                pickCover(event.target.files?.[0])
                event.target.value = ''
              }}
            />
            <div className="flex flex-wrap gap-2">
              <Button variant="outline" size="sm" disabled={cover.isPending} onClick={() => coverInput.current?.click()}>
                <ImageUp className="mr-1 h-3.5 w-3.5" /> {asset.thumbnail_kind === 'cover' ? 'Replace cover' : 'Upload cover'}
              </Button>
              {asset.thumbnail_kind === 'cover' && (
                <Button variant="ghost" size="sm" disabled={cover.isPending} onClick={() => cover.mutate(null)}>
                  <RotateCcw className="mr-1 h-3.5 w-3.5" /> {asset.asset_type === 'video' ? 'Use first frame' : 'Use page image'}
                </Button>
              )}
            </div>
          </section>
        )}

        {renditions.length > 1 && (
          <section className="space-y-2 border-t pt-3" aria-labelledby="sizes-heading">
            <h3 id="sizes-heading" className="text-sm font-medium">{renditions.length} sizes</h3>
            <p className="text-xs text-muted-foreground">Compose sends each network the size that fits it best, unless you choose one.</p>
            <ul className="divide-y rounded-md border">
              {renditions.map((size) => (
                <li key={size.id} className="flex items-center gap-3 p-2">
                  <span className="min-w-0 flex-1">
                    <span className="flex items-center gap-2 text-sm font-medium">
                      {sizeLabel({ id: size.id, name: size.name, width: size.width ?? undefined, height: size.height ?? undefined })}
                      {size.main && <Badge variant="secondary" className="text-[11px]">Main</Badge>}
                    </span>
                    <span className="block truncate text-xs text-muted-foreground">
                      {[size.name, size.file_size_bytes ? formatBytes(size.file_size_bytes) : null].filter(Boolean).join(' · ')}
                    </span>
                  </span>
                  {!size.main && (
                    <>
                      <Button variant="ghost" size="sm" disabled={sizes.isPending} onClick={() => sizes.mutate({ action: 'main', sizeId: size.id })}>
                        <Star className="mr-1 h-3.5 w-3.5" /> Make main
                      </Button>
                      <Button variant="ghost" size="sm" disabled={sizes.isPending} onClick={() => sizes.mutate({ action: 'split', sizeId: size.id })}>
                        <Unlink className="mr-1 h-3.5 w-3.5" /> Split out
                      </Button>
                    </>
                  )}
                </li>
              ))}
            </ul>
          </section>
        )}
      </DialogContent>
    </Dialog>
  )
}
