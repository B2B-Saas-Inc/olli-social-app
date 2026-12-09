import { useEffect, useState } from 'react'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { assetsApi } from '@/api/assets'
import { AssetThumb } from '@/components/library/AssetThumb'
import { Button } from '@/components/ui/button'
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { formatDuration } from '@/lib/composer'
import { sizeLabel } from '@/lib/mediaSizes'
import { apiErrorMessage } from '@/utils/apiError'
import type { Asset } from '@/types'

const MAX_SIZES = 6

interface Props {
  workspaceId: string
  videos: Asset[]
  open: boolean
  onOpenChange: (open: boolean) => void
  onMerged: () => void
}

/** Merges videos of the same content into one Library asset, keeping the one picked as the main size. */
export function MergeSizesDialog({ workspaceId, videos, open, onOpenChange, onMerged }: Props) {
  const queryClient = useQueryClient()
  // A video that already holds sizes is the natural main one.
  const [mainId, setMainId] = useState('')
  useEffect(() => {
    if (open) setMainId([...videos].sort((a, b) => (b.renditions?.length ?? 0) - (a.renditions?.length ?? 0))[0]?.id ?? '')
  }, [open, videos])

  const total = videos.reduce((sum, video) => sum + Math.max(1, video.renditions?.length ?? 0), 0)
  const tooMany = total > MAX_SIZES

  const merge = useMutation({
    mutationFn: () => assetsApi.mergeSizes(workspaceId, mainId, videos.filter((video) => video.id !== mainId).map((video) => video.id)),
    onSuccess: (asset) => {
      queryClient.invalidateQueries({ queryKey: ['assets', workspaceId] })
      toast.success(`Merged into “${asset.name}”, with ${asset.renditions?.length ?? total} sizes.`)
      onMerged()
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'The videos were not merged.')),
  })

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-lg">
        <DialogHeader>
          <DialogTitle>Merge {videos.length} videos into one</DialogTitle>
          <DialogDescription>
            Use this for the same video cut to different shapes. The Library shows one card, and each post can use the size that fits its network.
          </DialogDescription>
        </DialogHeader>

        <fieldset className="space-y-2">
          <legend className="mb-2 text-sm font-medium">Main size, whose name and preview the Library shows</legend>
          {videos.map((video) => (
            <label
              key={video.id}
              className="flex cursor-pointer items-center gap-3 rounded-md border p-2 has-[:checked]:border-primary has-[:checked]:bg-primary/5"
            >
              <input
                type="radio"
                name="main-size"
                className="accent-primary"
                checked={mainId === video.id}
                onChange={() => setMainId(video.id)}
              />
              <AssetThumb asset={video} className="h-12 w-16 shrink-0" iconClassName="h-5 w-5" />
              <span className="min-w-0">
                <span className="block truncate text-sm font-medium">{video.name}</span>
                <span className="block text-xs text-muted-foreground">
                  {[
                    video.width ? sizeLabel({ id: video.id, width: video.width ?? undefined, height: video.height ?? undefined }) : 'Shape not read yet',
                    video.duration ? formatDuration(video.duration) : null,
                    (video.renditions?.length ?? 0) > 1 ? `already ${video.renditions!.length} sizes` : null,
                  ].filter(Boolean).join(' · ')}
                </span>
              </span>
            </label>
          ))}
        </fieldset>

        {tooMany && (
          <p className="text-sm text-destructive">A video holds at most {MAX_SIZES} sizes; these add up to {total}.</p>
        )}

        <DialogFooter>
          <Button variant="outline" onClick={() => onOpenChange(false)}>Cancel</Button>
          <Button onClick={() => merge.mutate()} disabled={!mainId || tooMany || merge.isPending}>
            {merge.isPending ? 'Merging...' : `Merge ${total} sizes`}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}
