import { useState } from 'react'
import toast from 'react-hot-toast'
import { Loader2 } from 'lucide-react'
import { studioApi } from '@/api/studio'
import { useDisconnectFigma, useFigmaConnection, useImportFigmaTemplate } from '@/hooks/useStudio'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { apiErrorMessage } from '@/utils/apiError'

/** A link to one frame: figma.com, a file key, and the frame's node id. */
const FRAME_LINK = /^https:\/\/(www\.)?figma\.com\/(design|file|proto)\/[A-Za-z0-9]+\/.*[?&]node-id=\d+(-|%3A|:)\d+/i
const HOW_TO_COPY = 'In Figma, right-click the frame and choose Copy/Paste as, then Copy link to selection.'

/**
 * Brings one Figma frame in as a template. The person signs in to Figma first
 * (once), then pastes the frame's link.
 */
export function FigmaImportPanel({ workspaceId }: { workspaceId: string }) {
  const [url, setUrl] = useState('')
  const [connecting, setConnecting] = useState(false)
  const connection = useFigmaConnection(workspaceId, true)
  const importFrame = useImportFigmaTemplate(workspaceId)
  const disconnect = useDisconnectFigma(workspaceId)

  const trimmed = url.trim()
  const looksRight = FRAME_LINK.test(trimmed)
  const wrong = trimmed.length > 0 && !looksRight
  const status = connection.data

  async function connect() {
    setConnecting(true)
    try {
      window.location.assign(await studioApi.figmaAuthorizeUrl(workspaceId))
    } catch (error) {
      setConnecting(false)
      toast.error(apiErrorMessage(error, 'Figma could not be opened. Try again.'))
    }
  }

  function submit(event: React.FormEvent) {
    event.preventDefault()
    if (!looksRight) return
    importFrame.mutate(trimmed, {
      onSuccess: () => {
        toast.success('Importing the frame. This takes a few seconds.')
        setUrl('')
      },
      onError: (error) => toast.error(apiErrorMessage(error, 'The frame could not be imported.')),
    })
  }

  if (connection.isLoading) {
    return <div className="flex justify-center py-8"><Loader2 className="h-5 w-5 animate-spin text-muted-foreground" /></div>
  }
  if (connection.isError || !status) {
    return <p className="text-sm text-destructive">{apiErrorMessage(connection.error, 'Your Figma connection could not be checked.')}</p>
  }
  if (!status.configured) {
    return <p className="text-sm text-muted-foreground">Figma imports are not set up on this server yet.</p>
  }
  if (!status.connected) {
    return (
      <div className="flex flex-col items-start gap-3">
        <p className="max-w-prose text-sm text-muted-foreground">
          Connect your Figma account to bring a frame in as a template. Olli asks to read your files and your name,
          and never changes anything in Figma.
        </p>
        <Button onClick={connect} disabled={connecting}>
          {connecting && <Loader2 className="mr-2 h-4 w-4 animate-spin" />}
          Connect Figma
        </Button>
      </div>
    )
  }

  return (
    <form onSubmit={submit} className="space-y-4">
      <div className="space-y-1.5">
        <Label htmlFor="figma-frame-link">Link to the frame</Label>
        <div className="flex flex-col gap-2 sm:flex-row">
          <Input
            id="figma-frame-link"
            type="url"
            inputMode="url"
            value={url}
            onChange={(e) => setUrl(e.target.value)}
            placeholder="https://www.figma.com/design/…?node-id=1-2"
            aria-describedby="figma-frame-help"
            aria-invalid={wrong}
            className="sm:flex-1"
          />
          <Button type="submit" disabled={!looksRight || importFrame.isPending} className="shrink-0">
            {importFrame.isPending && <Loader2 className="mr-2 h-4 w-4 animate-spin" />}
            Import frame
          </Button>
        </div>
        <p id="figma-frame-help" className={wrong ? 'text-xs text-destructive' : 'text-xs text-muted-foreground'}>
          {wrong ? `That is not a link to one frame. ${HOW_TO_COPY}` : HOW_TO_COPY}
        </p>
      </div>
      <p className="max-w-prose text-sm text-muted-foreground">
        Text, plain shapes and pictures come in as layers you can edit. Icons, gradients and anything rotated come in
        as flat pictures. Text written as {'{{title}}'} or {'{{author}}'}, and a picture layer named {'{{image}}'},
        are filled from your RSS feed. Importing uses no AI requests.
      </p>
      <p className="text-xs text-muted-foreground">
        Connected{status.handle ? ` as ${status.handle}` : ''}.{' '}
        <button
          type="button"
          className="underline underline-offset-2 hover:text-foreground"
          disabled={disconnect.isPending}
          onClick={() => disconnect.mutate(undefined, {
            onSuccess: () => toast.success('Figma disconnected'),
            onError: (error) => toast.error(apiErrorMessage(error, 'Figma could not be disconnected.')),
          })}
        >
          Disconnect
        </button>
      </p>
    </form>
  )
}
