import { FileText, Image, Link as LinkIcon, Loader2, Quote, Video } from 'lucide-react'
import { cn } from '@/lib/utils'
import type { Asset } from '@/types'

const icons: Record<Asset['asset_type'], React.ElementType> = {
  image: Image,
  video: Video,
  link: LinkIcon,
  quote: Quote,
  document: FileText,
}

/** The picture a Library file is recognised by: its thumbnail, the image itself, or its type's icon. */
export function AssetThumb({ asset, className, iconClassName }: { asset: Asset; className?: string; iconClassName?: string }) {
  const Icon = icons[asset.asset_type] ?? FileText
  const src = asset.thumbnail_url || (asset.asset_type === 'image' ? asset.file_url : null)
  const sizes = asset.renditions?.length ?? 0
  const pending = asset.preview_status === 'pending' && !src

  return (
    <div className={cn('relative flex items-center justify-center overflow-hidden rounded-lg bg-muted', className)}>
      {src ? (
        <img src={src} alt="" loading="lazy" className="h-full w-full object-cover" />
      ) : (
        <Icon className={cn('h-12 w-12 text-muted-foreground', iconClassName)} aria-hidden="true" />
      )}
      {asset.asset_type === 'video' && src && (
        <span className="absolute bottom-1.5 left-1.5 rounded bg-surface-backdrop/60 p-1 text-text-on-brand">
          <Video className="h-3 w-3" aria-hidden="true" />
          <span className="sr-only">Video</span>
        </span>
      )}
      {sizes > 1 && (
        <span className="absolute right-1.5 top-1.5 rounded bg-surface-backdrop/70 px-1.5 py-0.5 text-[11px] font-medium text-text-on-brand">
          {sizes} sizes
        </span>
      )}
      {pending && (
        <span className="absolute bottom-1.5 right-1.5 flex items-center gap-1 rounded bg-background/90 px-1.5 py-0.5 text-[11px] text-muted-foreground">
          <Loader2 className="h-3 w-3 animate-spin" aria-hidden="true" /> Making preview
        </span>
      )}
    </div>
  )
}
