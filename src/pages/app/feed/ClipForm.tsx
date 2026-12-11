import { useEffect, useId, useState } from 'react'
import { useMutation, useQuery } from '@tanstack/react-query'
import { feedApi, type FeedItem } from '@/api/feed'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { apiErrorMessage } from '@/utils/apiError'

const QUOTE_LIMIT = 500
const NOTE_LIMIT = 140

const webAddress = (value: string) => {
  try {
    const url = new URL(value.trim())
    return url.protocol === 'http:' || url.protocol === 'https:' ? url.toString() : null
  } catch {
    return null
  }
}

interface ClipFormProps {
  workspaceId: string
  isAdmin: boolean
  onClipped: (item: FeedItem) => void
  onCancel: () => void
}

// Clipping in the app (spec 6.6): a link, an optional quote and an optional note.
// The page is read once the link is valid, and the form says where the clip lands.
export function ClipForm({ workspaceId, isAdmin, onClipped, onCancel }: ClipFormProps) {
  const id = useId()
  const [url, setUrl] = useState('')
  const [quote, setQuote] = useState('')
  const [note, setNote] = useState('')
  const [debounced, setDebounced] = useState<string | null>(null)

  useEffect(() => {
    const timer = setTimeout(() => setDebounced(webAddress(url)), 500)
    return () => clearTimeout(timer)
  }, [url])

  const preview = useQuery({
    queryKey: ['feed-preview', workspaceId, debounced],
    queryFn: () => feedApi.preview(workspaceId, debounced!),
    enabled: !!debounced,
    retry: false,
    staleTime: 5 * 60_000,
  })

  const clip = useMutation({
    mutationFn: () => feedApi.clip(workspaceId, { url: url.trim(), quote: quote.trim() || undefined, note: note.trim() || undefined }),
    onSuccess: (item) => {
      setUrl('')
      setQuote('')
      setNote('')
      onClipped(item)
    },
  })

  const valid = !!webAddress(url)
  const existing = preview.data?.existing_item_id ? preview.data.existing_status : null

  return (
    <form
      className="flex flex-col gap-4 rounded-lg border border-border-default bg-surface-raised p-4"
      aria-label="Clip content"
      onSubmit={(event) => {
        event.preventDefault()
        if (valid) clip.mutate()
      }}
    >
      <div className="flex flex-col gap-1.5">
        <Label htmlFor={`${id}-url`}>Link</Label>
        <Input
          id={`${id}-url`}
          type="url"
          inputMode="url"
          required
          autoFocus
          placeholder="https://"
          value={url}
          onChange={(event) => setUrl(event.target.value)}
          aria-describedby={`${id}-preview`}
        />
      </div>

      <div id={`${id}-preview`} aria-live="polite">
        {preview.isFetching && <p className="text-sm text-text-tertiary">Reading the page…</p>}
        {preview.isError && (
          <p className="text-sm text-text-secondary">
            {apiErrorMessage(preview.error, 'That page could not be read.')} You can still clip it.
          </p>
        )}
        {preview.data && !preview.isFetching && (
          <div className="flex gap-3 rounded-md bg-surface-muted p-3">
            {preview.data.image_url && (
              // The page's own picture, shown only here before the clip is saved.
              <img src={preview.data.image_url} alt="" referrerPolicy="no-referrer" className="h-16 w-28 shrink-0 rounded object-contain" />
            )}
            <div className="min-w-0">
              <p className="text-xs text-text-tertiary">{preview.data.site_name}</p>
              <p className="font-medium text-text-primary">{preview.data.title || preview.data.url}</p>
              {preview.data.description && <p className="line-clamp-2 text-sm text-text-secondary">{preview.data.description}</p>}
              {existing && (
                <p className="mt-1 text-sm text-status-warning-text">
                  {existing === 'approved' ? 'This link is already in the feed.' : 'This link is waiting for approval. Your quote and note will be added to it.'}
                </p>
              )}
            </div>
          </div>
        )}
      </div>

      <div className="flex flex-col gap-1.5">
        <Label htmlFor={`${id}-quote`}>Quote from the page (optional)</Label>
        <Textarea
          id={`${id}-quote`}
          rows={2}
          maxLength={QUOTE_LIMIT}
          value={quote}
          onChange={(event) => setQuote(event.target.value)}
          aria-describedby={`${id}-quote-count`}
        />
        <p id={`${id}-quote-count`} className="text-xs text-text-tertiary">{quote.length} of {QUOTE_LIMIT}</p>
      </div>

      <div className="flex flex-col gap-1.5">
        <Label htmlFor={`${id}-note`}>Why the team should share it (optional)</Label>
        <Input
          id={`${id}-note`}
          maxLength={NOTE_LIMIT}
          value={note}
          onChange={(event) => setNote(event.target.value)}
          aria-describedby={`${id}-note-count`}
        />
        <p id={`${id}-note-count`} className="text-xs text-text-tertiary">{note.length} of {NOTE_LIMIT}</p>
      </div>

      {clip.isError && (
        <p role="alert" className="text-sm text-status-negative-text">
          {apiErrorMessage(clip.error, 'The clip could not be saved.')}
        </p>
      )}

      <div className="flex flex-wrap items-center gap-3">
        <Button type="submit" disabled={!valid || clip.isPending || existing === 'approved'}>
          {clip.isPending ? 'Clipping…' : 'Clip to feed'}
        </Button>
        <p className="text-sm text-text-secondary">
          {isAdmin ? 'Added to the feed straight away, because you are an admin.' : 'Goes to an admin for approval first.'}
        </p>
        <Button type="button" variant="ghost" className="ml-auto" onClick={onCancel}>
          Cancel
        </Button>
      </div>
    </form>
  )
}
