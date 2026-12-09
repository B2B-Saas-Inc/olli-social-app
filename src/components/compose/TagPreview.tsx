import { parseMentions, renderMentions } from '@/lib/mentions'
import { PLATFORM_NAMES } from '@/lib/social'
import type { SocialPlatform } from '@/types'

/** The text as this network will show it, when it tags anyone. */
export function TagPreview({ platform, text }: { platform: SocialPlatform; text: string }) {
  if (!parseMentions(text).length) return null
  return (
    <div className="rounded-md bg-muted/60 px-3 py-2 text-xs">
      <p className="font-medium text-muted-foreground">Sent to {PLATFORM_NAMES[platform]} as</p>
      <p className="mt-1 whitespace-pre-wrap break-words text-foreground">{renderMentions(platform, text)}</p>
    </div>
  )
}
