import { useEffect, useRef, useState, type Dispatch, type SetStateAction } from 'react'
import { assetsApi } from '@/api/assets'
import { assetMedia, measureMedia } from '@/lib/mediaInfo'
import { COMPOSER_PLATFORMS, resolvePost, setPlatformMedia, type ComposerState } from '@/lib/composer'
import type { SocialPlatform } from '@/types'

type Props = { workspaceId: string; state: ComposerState; onChange: Dispatch<SetStateAction<ComposerState>> }
type Target = SocialPlatform | 'original'

function link(state: ComposerState, target: Target) {
  const text = target === 'original' ? state.text : state.versions[target]?.text
  return text?.match(/https?:\/\/[^\s<>"']+/i)?.[0].replace(/[.,!?;:)\]]+$/, '') ?? ''
}

function attachment(state: ComposerState, target: Target) {
  return target === 'original' ? state.media : resolvePost(state, target).media
}

function LinkLookup({ workspaceId, state, onChange, target }: Props & { target: Target }) {
  const url = link(state, target)
  const occupied = !!attachment(state, target)
  // A URL already present when opening a saved draft is not a new insertion.
  const last = useRef(url)
  const [message, setMessage] = useState('')
  useEffect(() => {
    if (last.current === url) return
    last.current = url
    setMessage('')
    if (!url || occupied) return
    const controller = new AbortController()
    const timer = setTimeout(async () => {
      setMessage('Looking for a link image…')
      try {
        const asset = await assetsApi.linkImage(workspaceId, url, controller.signal)
        if (controller.signal.aborted) return
        if (!asset) { setMessage('No share image found. You can add one manually.'); return }
        const media = assetMedia(asset)
        const size = media.url && media.type ? await measureMedia(media.url, media.type) : {}
        if (controller.signal.aborted) return
        onChange((current) => {
          if (link(current, target) !== url || attachment(current, target)) return current
          const image = { ...media, ...size }
          return target === 'original' ? { ...current, media: image } : setPlatformMedia(current, target, image)
        })
        setMessage('')
      } catch {
        if (!controller.signal.aborted) setMessage('Could not retrieve the link image. You can add one manually.')
      }
    }, 750)
    return () => { clearTimeout(timer); controller.abort() }
  }, [workspaceId, target, url, occupied, onChange])
  return message && !occupied ? <p role="status" className="text-sm text-muted-foreground">{message}</p> : null
}

export function DraftLinkImage(props: Props) {
  return <>{(['original', ...COMPOSER_PLATFORMS] as const).map((target) => <LinkLookup key={target} {...props} target={target} />)}</>
}
