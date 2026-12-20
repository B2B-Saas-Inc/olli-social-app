import { useState } from 'react'
import toast from 'react-hot-toast'
import { Loader2, Sparkles } from 'lucide-react'
import { useGenerateStudioTemplate } from '@/hooks/useStudio'
import { SizeChoice } from '@/components/studio/SizeChoice'
import { Button } from '@/components/ui/button'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import type { StackSize } from '@/lib/studio/sizes'
import { apiErrorMessage } from '@/utils/apiError'

const MAX_PROMPT = 1000

/** Olli designs a template from a description. One AI request each time. */
export function DescribeDesignPanel({ workspaceId }: { workspaceId: string }) {
  const [prompt, setPrompt] = useState('')
  const [size, setSize] = useState<StackSize['key']>('1:1')
  const generate = useGenerateStudioTemplate(workspaceId)
  const trimmed = prompt.trim()

  function submit(event: React.FormEvent) {
    event.preventDefault()
    if (!trimmed) return
    generate.mutate({ prompt: trimmed, size }, {
      onSuccess: () => {
        toast.success('Designing your template. This takes about half a minute.')
        setPrompt('')
      },
      onError: (error) => toast.error(apiErrorMessage(error, 'The design could not be started.')),
    })
  }

  return (
    <form onSubmit={submit} className="grid gap-5 md:grid-cols-[minmax(0,1fr)_17rem]">
      <div className="space-y-1.5">
        <Label htmlFor="studio-design-prompt">What should the template look like?</Label>
        <Textarea
          id="studio-design-prompt"
          rows={5}
          maxLength={MAX_PROMPT}
          value={prompt}
          onChange={(e) => setPrompt(e.target.value)}
          placeholder="A bold hiring announcement: big headline, the role and location underneath, our logo in a corner."
          aria-describedby="studio-design-help"
        />
        <p id="studio-design-help" className="flex justify-between gap-3 text-xs text-muted-foreground">
          <span>
            Olli uses your brand kit's colours and fonts when you have one. Say if it is for posts from your blog or
            RSS feed, and it comes ready to fill from each article. Each design uses one AI request.
          </span>
          <span className="shrink-0 tabular-nums">{prompt.length}/{MAX_PROMPT}</span>
        </p>
      </div>
      <div className="flex flex-col justify-between gap-4">
        <SizeChoice label="Size" value={size} onChange={setSize} disabled={generate.isPending} />
        <Button type="submit" disabled={!trimmed || generate.isPending}>
          {generate.isPending ? <Loader2 className="mr-2 h-4 w-4 animate-spin" /> : <Sparkles className="mr-2 h-4 w-4" />}
          Design template
        </Button>
      </div>
    </form>
  )
}
