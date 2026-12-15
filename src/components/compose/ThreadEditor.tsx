import { Plus, X } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { MentionTextarea } from '@/components/compose/MentionTextarea'
import { TagPreview } from '@/components/compose/TagPreview'
import { renderMentions } from '@/lib/mentions'
import { MAX_THREAD_REPLIES, splitThread } from '@/lib/composer'
import { PLATFORM_TEXT_LIMITS, postLength } from '@/lib/social'
import { cn } from '@/lib/utils'

interface Props {
  posts: string[]
  onChange: (posts: string[]) => void
  /** The thread position of posts[0]: 1 for a whole thread, 2 for its replies. */
  firstPosition?: number
  /** How many of these X has already accepted. They cannot change. */
  locked?: number
}

/** The posts of an X thread, each replying to the one above it. */
export function ThreadEditor({ posts, onChange, firstPosition = 1, locked = 0 }: Props) {
  const limit = PLATFORM_TEXT_LIMITS.twitter
  const xLength = (post: string) => postLength('twitter', renderMentions('twitter', post))
  const tooLong = posts.some((post) => xLength(post) > limit)
  const full = posts.length + firstPosition - 2 >= MAX_THREAD_REPLIES

  return (
    <div className="space-y-3">
      <ol className="space-y-3">
        {posts.map((post, index) => {
          const position = index + firstPosition
          const name = position === 1 ? 'First post' : `Reply ${position - 1}`
          const length = xLength(post)
          return (
            <li key={position} className={cn('space-y-1', position > 1 && 'border-l-2 pl-3')}>
              <div className="flex items-center justify-between gap-2">
                <span className="text-xs font-medium">{name}{index < locked && ' (already on X)'}</span>
                <span className={cn('text-xs tabular-nums', length > limit ? 'font-medium text-destructive' : 'text-muted-foreground')}>
                  {length} / {limit}
                </span>
              </div>
              <div className="flex items-start gap-1">
                <MentionTextarea
                  value={post}
                  readOnly={index < locked}
                  aria-label={name}
                  aria-invalid={length > limit}
                  onChange={(next) => onChange(posts.map((p, i) => (i === index ? next : p)))}
                  placeholder={position === 1 ? 'Write your X post...' : 'Write the reply...'}
                  className={cn('min-h-[96px]', index < locked && 'bg-muted')}
                />
                {position > 1 && index >= locked && (
                  <Button
                    type="button"
                    variant="ghost"
                    size="icon"
                    aria-label={`Remove ${name.toLowerCase()}`}
                    onClick={() => onChange(posts.filter((_, i) => i !== index))}
                  >
                    <X className="h-4 w-4" />
                  </Button>
                )}
              </div>
              <TagPreview platform="twitter" text={post} />
            </li>
          )
        })}
      </ol>
      <div className="flex flex-wrap gap-2">
        <Button type="button" variant="outline" size="sm" disabled={full} onClick={() => onChange([...posts, ''])}>
          <Plus className="mr-1 h-3.5 w-3.5" /> Add reply
        </Button>
        {tooLong && locked === 0 && (
          <Button type="button" variant="outline" size="sm" onClick={() => onChange(posts.flatMap((post) => splitThread(post)))}>
            Split long posts into replies
          </Button>
        )}
      </div>
    </div>
  )
}
