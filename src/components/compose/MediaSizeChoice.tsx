import { resolvePost, setOriginalSize, setPlatformSize, type ComposerState } from '@/lib/composer'
import { sizeLabel } from '@/lib/mediaSizes'
import { PLATFORM_NAMES } from '@/lib/social'
import { cn } from '@/lib/utils'
import type { SocialPlatform } from '@/types'

interface Props {
  state: ComposerState
  /** Absent on the Original tab. */
  platform?: SocialPlatform
  onChange: (update: (current: ComposerState) => ComposerState) => void
}

/** For a video or Studio image with several sizes: which size goes out, on the Original tab or for one network. */
export function MediaSizeChoice({ state, platform, onChange }: Props) {
  const own = platform ? state.versions[platform] : undefined
  const media = platform && own?.media !== undefined ? own.media : state.media
  const sizes = media?.sizes ?? []
  if (sizes.length < 2) return null

  const legend = sizes[0]?.type?.startsWith('image/') ? 'Image size' : 'Video size'
  const chosen = platform ? own?.size ?? null : state.fitSizes === false ? state.media?.id ?? null : null
  const choose = (id: string | null) =>
    onChange((current) => (platform ? setPlatformSize(current, platform, id) : setOriginalSize(current, id)))
  const options = [
    { id: null, label: platform ? 'Same as original' : 'Best fit for each network' },
    ...sizes.map((size) => ({ id: size.id, label: sizeLabel(size) })),
  ]

  let note = 'Each network gets the size closest to the shape it shows best. Choose one to send it everywhere.'
  if (platform) {
    const sent = resolvePost(state, platform)
    const label = sent.media ? sizeLabel({ id: sent.media.id, name: sent.media.name, width: sent.media.width, height: sent.media.height }) : ''
    note = sent.sizeChoice === 'best_fit'
      ? `${PLATFORM_NAMES[platform]} gets ${label}, the best fit.`
      : sent.sizeChoice === 'original'
        ? `${PLATFORM_NAMES[platform]} gets ${label}, the size chosen on Original.`
        : `${PLATFORM_NAMES[platform]} gets ${label}.`
  }

  return (
    <fieldset className="space-y-1.5">
      <legend className="text-sm font-medium">{legend}</legend>
      <div role="radiogroup" aria-label={legend} className="flex flex-wrap gap-1.5">
        {options.map((option) => (
          <button
            key={option.id ?? 'default'}
            type="button"
            role="radio"
            aria-checked={chosen === option.id}
            onClick={() => choose(option.id)}
            className={cn(
              'rounded-full border px-3 py-1 text-xs tabular-nums transition-colors hover:bg-muted',
              chosen === option.id && 'border-primary bg-primary/10 font-medium text-foreground hover:bg-primary/10'
            )}
          >
            {option.label}
          </button>
        ))}
      </div>
      <p className="text-xs text-muted-foreground">{note}</p>
    </fieldset>
  )
}
