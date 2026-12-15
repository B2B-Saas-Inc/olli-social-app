import { useState } from 'react'
import { ImageOff } from 'lucide-react'
import { useLibraryImages } from '@/hooks/useStudio'
import { useWorkspace } from '@/hooks/useWorkspace'
import { SearchInput } from '@/components/shared/SearchInput'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import type { Asset } from '@/types'

interface LibraryImagePickerProps {
  open: boolean
  onOpenChange: (open: boolean) => void
  title: string
  description?: string
  onPick: (asset: Asset) => void
}

/** A grid of the Library's images to choose one from. */
export function LibraryImagePicker({ open, onOpenChange, title, description, onPick }: LibraryImagePickerProps) {
  const { workspaceId } = useWorkspace()
  const [search, setSearch] = useState('')
  const query = useLibraryImages(workspaceId, search, open)
  const assets = query.data?.assets ?? []

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-3xl">
        <DialogHeader>
          <DialogTitle>{title}</DialogTitle>
          {description && <DialogDescription>{description}</DialogDescription>}
        </DialogHeader>
        <SearchInput onSearch={setSearch} placeholder="Search images" />
        <div className="max-h-[60vh] min-h-48 overflow-y-auto">
          {query.isLoading ? (
            <LoadingSpinner />
          ) : assets.length === 0 ? (
            <div className="flex flex-col items-center gap-2 py-12 text-center text-sm text-muted-foreground">
              <ImageOff className="h-6 w-6" />
              {search ? 'No images match that search.' : 'The Library has no images yet. Upload some in Library first.'}
            </div>
          ) : (
            <ul className="grid grid-cols-3 gap-3 sm:grid-cols-4">
              {assets.map((asset) => (
                <li key={asset.id}>
                  <button
                    type="button"
                    onClick={() => {
                      onPick(asset)
                      onOpenChange(false)
                    }}
                    className="group block w-full overflow-hidden rounded-md border text-left focus:outline-none focus-visible:ring-2 focus-visible:ring-ring"
                  >
                    <img
                      src={asset.thumbnail_url || asset.file_url || asset.url}
                      alt=""
                      loading="lazy"
                      className="aspect-square w-full bg-muted object-cover transition group-hover:opacity-90"
                    />
                    <span className="block truncate px-2 py-1 text-xs text-muted-foreground">{asset.name}</span>
                  </button>
                </li>
              ))}
            </ul>
          )}
        </div>
      </DialogContent>
    </Dialog>
  )
}
