import { useEffect, useState } from 'react'
import { feedApi } from '@/api/feed'

/** Olli's own copy of a Feed item's picture. The API needs the session, so it is fetched, not linked. */
export function useFeedPicture(workspaceId: string, itemId: string | null | undefined): string | null {
  const [src, setSrc] = useState<string | null>(null)
  useEffect(() => {
    setSrc(null)
    if (!itemId || !workspaceId) return
    let url: string | null = null
    let stale = false
    feedApi.image(workspaceId, itemId, 'card')
      .then((blob) => {
        if (stale) return
        url = URL.createObjectURL(blob)
        setSrc(url)
      })
      .catch(() => undefined)
    return () => {
      stale = true
      if (url) URL.revokeObjectURL(url)
    }
  }, [workspaceId, itemId])
  return src
}
