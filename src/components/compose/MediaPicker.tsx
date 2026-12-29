import { useCallback, useRef, useState } from 'react'
import { useInfiniteQuery } from '@tanstack/react-query'
import { ImagePlus, Loader2, Upload } from 'lucide-react'
import { assetsApi } from '@/api/assets'
import { AssetThumb } from '@/components/library/AssetThumb'
import { SearchInput } from '@/components/shared/SearchInput'
import { Button } from '@/components/ui/button'
import { Popover, PopoverContent, PopoverTrigger } from '@/components/ui/popover'
import { cn } from '@/lib/utils'
import type { Asset } from '@/types'

type Kind = 'all' | 'image' | 'video'

const KINDS: { value: Kind; label: string }[] = [
  { value: 'all', label: 'All' },
  { value: 'image', label: 'Images' },
  { value: 'video', label: 'Videos' },
]
const PER_PAGE = 18
const COLUMNS = 3

interface Props {
  workspaceId: string
  /** The button's text. */
  label: string
  disabled?: boolean
  /** Images only, for a thumbnail. */
  imagesOnly?: boolean
  selectedId?: string
  /** What the upload accepts, said under the button. */
  uploadHint: string
  onPick: (asset: Asset) => void
  onUpload: () => void
  variant?: 'outline' | 'ghost'
}

/** Picks an image or video from the Library, or opens the file chooser to upload one. */
export function MediaPicker({ workspaceId, label, disabled, imagesOnly = false, selectedId, uploadHint, onPick, onUpload, variant = 'outline' }: Props) {
  const [open, setOpen] = useState(false)
  const [kind, setKind] = useState<Kind>(imagesOnly ? 'image' : 'all')
  const [search, setSearch] = useState('')
  const grid = useRef<HTMLDivElement>(null)
  const changeSearch = useCallback((value: string) => setSearch(value), [])

  const types = kind === 'all' ? 'image,video' : kind
  const query = useInfiniteQuery({
    queryKey: ['assets', workspaceId, 'picker', types, search],
    queryFn: ({ pageParam }) => assetsApi.list(workspaceId, { asset_type: types, search: search || undefined, page: pageParam, per_page: PER_PAGE }),
    initialPageParam: 1,
    getNextPageParam: (last) => (last.meta && last.meta.page < last.meta.total_pages ? last.meta.page + 1 : undefined),
    enabled: open && !!workspaceId,
  })
  // A link or quote has no file to post.
  const assets = (query.data?.pages ?? []).flatMap((page) => page.assets).filter((asset) => !!asset.file_url)

  const pick = (asset: Asset) => {
    setOpen(false)
    onPick(asset)
  }

  // Arrow keys move between tiles, a row at a time up and down.
  const moveFocus = (event: React.KeyboardEvent<HTMLButtonElement>, index: number) => {
    const step = { ArrowRight: 1, ArrowLeft: -1, ArrowDown: COLUMNS, ArrowUp: -COLUMNS }[event.key]
    if (!step) return
    event.preventDefault()
    const tiles = grid.current?.querySelectorAll<HTMLButtonElement>('[data-tile]')
    tiles?.[Math.min(Math.max(index + step, 0), tiles.length - 1)]?.focus()
  }

  const emptyText = search
    ? `Nothing in the Library matches “${search}”.`
    : imagesOnly || kind === 'image' ? 'No images in the Library yet.' : kind === 'video' ? 'No videos in the Library yet.' : 'No images or videos in the Library yet.'

  return (
    <Popover open={open} onOpenChange={setOpen}>
      <PopoverTrigger asChild>
        <Button type="button" variant={variant} size="sm" disabled={disabled}>
          <ImagePlus className="h-4 w-4" aria-hidden /> {label}
        </Button>
      </PopoverTrigger>
      <PopoverContent align="start" className="w-[26rem] max-w-[calc(100vw-2rem)] p-0">
        <div className="space-y-2 border-b p-3">
          <div className="flex items-center justify-between gap-2">
            <p className="text-sm font-medium">From the Library</p>
            {!imagesOnly && (
              <div role="radiogroup" aria-label="Show" className="flex rounded-md bg-muted p-0.5">
                {KINDS.map((option) => (
                  <button
                    key={option.value}
                    type="button"
                    role="radio"
                    aria-checked={kind === option.value}
                    onClick={() => setKind(option.value)}
                    className={cn(
                      'rounded px-2.5 py-1 text-xs font-medium text-muted-foreground transition-colors',
                      kind === option.value && 'bg-background text-foreground shadow-sm'
                    )}
                  >
                    {option.label}
                  </button>
                ))}
              </div>
            )}
          </div>
          <SearchInput onSearch={changeSearch} placeholder="Search by name" className="w-full" />
        </div>

        <div className="max-h-80 overflow-y-auto p-3">
          {query.isLoading ? (
            <div className="flex h-32 items-center justify-center text-muted-foreground">
              <Loader2 className="h-5 w-5 animate-spin" aria-label="Loading the Library" />
            </div>
          ) : query.isError ? (
            <p className="py-8 text-center text-sm text-muted-foreground">The Library did not load. Close this and try again.</p>
          ) : assets.length === 0 ? (
            <p className="py-8 text-center text-sm text-muted-foreground">{emptyText}</p>
          ) : (
            <>
              <div ref={grid} className="grid grid-cols-3 gap-2">
                {assets.map((asset, index) => (
                  <button
                    key={asset.id}
                    type="button"
                    data-tile
                    onClick={() => pick(asset)}
                    onKeyDown={(event) => moveFocus(event, index)}
                    aria-label={`${asset.name}${(asset.renditions?.length ?? 0) > 1 ? `, ${asset.renditions!.length} sizes` : ''}`}
                    aria-current={asset.id === selectedId || asset.renditions?.some((size) => size.id === selectedId) ? 'true' : undefined}
                    className="group min-w-0 rounded-md text-left focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring aria-[current]:ring-2 aria-[current]:ring-primary"
                  >
                    <AssetThumb asset={asset} className="aspect-square w-full rounded-md transition-opacity group-hover:opacity-90" iconClassName="h-7 w-7" />
                    <span className="mt-1 block truncate text-xs text-muted-foreground">{asset.name}</span>
                  </button>
                ))}
              </div>
              {query.hasNextPage && (
                <Button type="button" variant="ghost" size="sm" className="mt-2 w-full" disabled={query.isFetchingNextPage} onClick={() => query.fetchNextPage()}>
                  {query.isFetchingNextPage ? 'Loading...' : 'Load more'}
                </Button>
              )}
            </>
          )}
        </div>

        <div className="flex items-center justify-between gap-3 border-t p-3">
          <span className="text-xs text-muted-foreground">{uploadHint}</span>
          <Button
            type="button"
            size="sm"
            onClick={() => {
              setOpen(false)
              onUpload()
            }}
          >
            <Upload className="mr-1 h-3.5 w-3.5" /> Upload from computer
          </Button>
        </div>
      </PopoverContent>
    </Popover>
  )
}
