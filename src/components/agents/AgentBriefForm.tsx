import { useState } from 'react'
import { Link } from 'react-router-dom'
import toast from 'react-hot-toast'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Label } from '@/components/ui/label'
import { RadioGroup, RadioGroupItem } from '@/components/ui/radio-group'
import { Textarea } from '@/components/ui/textarea'
import { useStartAgentRun } from '@/hooks/useAgentRuns'
import { useStudioTemplates } from '@/hooks/useStudio'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useFeatureEnabled } from '@/hooks/usePlanFeatures'
import { apiErrorMessage } from '@/utils/apiError'
import { NETWORK_NAMES, type AgentBrief, type AgentNetwork, type AgentRun } from '@/api/agentRuns'

const ANGLES: Array<[string, string]> = [
  ['', 'Let the agents choose'],
  ['story', 'A story'],
  ['lesson', 'A lesson learned'],
  ['opinion', 'An opinion'],
  ['how_to', 'How to'],
  ['behind_the_scenes', 'Behind the scenes'],
  ['news', 'News'],
]

const URL_LINE = /^https?:\/\/\S+$/i

type ImageMode = 'none' | 'freeform' | 'template'
const IMAGE_MODES: Array<[ImageMode, string, string?]> = [
  ['none', 'No image'],
  ['freeform', 'Let Olli design one', 'A one-off design made for these posts, in your brand colours.'],
  ['template', 'Use a Studio template', 'Olli fills in the template with words from the posts.'],
]

interface Props {
  campaignId?: string
  defaultGoal?: string
  /** A past run's brief to start from, to change it and run it again. */
  initial?: AgentBrief
  onStarted: (run: AgentRun) => void
}

const sourceLines = (brief?: AgentBrief) =>
  (brief?.sources ?? []).map((source) => source.url ?? source.text ?? '').filter(Boolean).join('\n')

/**
 * What to ask the agents for. They write one draft per network, as the person
 * asking, and save it to Drafts; nothing is posted until someone schedules it.
 */
export function AgentBriefForm({ campaignId, defaultGoal = '', initial, onStarted }: Props) {
  const [goal, setGoal] = useState(initial?.goal ?? defaultGoal)
  const [networks, setNetworks] = useState<AgentNetwork[]>(initial?.platforms?.length ? initial.platforms : ['linkedin'])
  const [sources, setSources] = useState(sourceLines(initial))
  const [angle, setAngle] = useState(initial?.angle ?? '')
  const [imageMode, setImageMode] = useState<ImageMode>(initial?.image?.mode ?? 'none')
  const [templateId, setTemplateId] = useState(initial?.image?.mode === 'template' ? initial.image.template_id : '')
  const start = useStartAgentRun()

  const { workspaceId, workspaceSlug } = useWorkspace()
  const studio = useFeatureEnabled(workspaceSlug, 'studio')
  const templates = useStudioTemplates(workspaceId, studio && imageMode === 'template')
  const ready = (templates.data?.templates ?? []).filter((template) => template.status === 'ready')
  // undefined: no image. null: a template is still to be chosen.
  const image: AgentBrief['image'] | null =
    !studio || imageMode === 'none' ? undefined
      : imageMode === 'freeform' ? { mode: 'freeform' }
        : ready.some((template) => template.id === templateId) ? { mode: 'template', template_id: templateId } : null

  const toggle = (network: AgentNetwork, on: boolean) =>
    setNetworks((current) => (on ? [...current, network] : current.filter((n) => n !== network)))

  const submit = (event: React.FormEvent) => {
    event.preventDefault()
    const lines = sources.split('\n').map((line) => line.trim()).filter(Boolean)
    start.mutate(
      {
        goal: goal.trim(),
        platforms: networks,
        sources: lines.map((line) => (URL_LINE.test(line) ? { url: line } : { text: line })),
        campaign_id: campaignId ?? initial?.campaign_id,
        author_ids: initial?.author_ids,
        angle: angle || undefined,
        ...(studio && image && { image }),
      },
      {
        onSuccess: onStarted,
        onError: (error) => toast.error(apiErrorMessage(error, 'The agents could not start.')),
      },
    )
  }

  return (
    <form onSubmit={submit} className="space-y-4">
      <div className="space-y-1.5">
        <Label htmlFor="agent-goal">What should the posts say?</Label>
        <Textarea
          id="agent-goal"
          value={goal}
          onChange={(e) => setGoal(e.target.value)}
          rows={3}
          placeholder="Our Lisbon office opens on 3 March. We're hiring for engineering and support."
          required
        />
      </div>

      <fieldset className="space-y-1.5">
        <legend className="text-sm font-medium">Networks</legend>
        <div className="flex flex-wrap gap-x-4 gap-y-2">
          {(Object.keys(NETWORK_NAMES) as AgentNetwork[]).map((network) => (
            <label key={network} className="flex items-center gap-2 text-sm">
              <Checkbox checked={networks.includes(network)} onCheckedChange={(on) => toggle(network, on === true)} />
              {NETWORK_NAMES[network]}
            </label>
          ))}
        </div>
        {networks.includes('instagram') && imageMode === 'none' && (
          <p className="text-xs text-text-secondary">
            Instagram posts need a photo or video: the agents write the caption, and you add the image in the editor,
            or have Studio make one below.
          </p>
        )}
      </fieldset>

      <div className="space-y-1.5">
        <Label htmlFor="agent-sources">Sources (optional)</Label>
        <Textarea
          id="agent-sources"
          value={sources}
          onChange={(e) => setSources(e.target.value)}
          rows={2}
          placeholder="One link or fact per line. The agents use only what you give them and what Olli knows."
        />
      </div>

      <div className="space-y-1.5">
        <Label htmlFor="agent-angle">Angle</Label>
        <select
          id="agent-angle"
          value={angle}
          onChange={(e) => setAngle(e.target.value)}
          className="h-9 w-full rounded-md border border-border-subtle bg-transparent px-3 text-sm"
        >
          {ANGLES.map(([value, label]) => (
            <option key={value} value={value}>{label}</option>
          ))}
        </select>
      </div>

      {studio && (
        <fieldset className="space-y-2">
          <legend className="text-sm font-medium">Image</legend>
          <RadioGroup value={imageMode} onValueChange={(value) => setImageMode(value as ImageMode)} aria-label="Image" className="gap-2">
            {IMAGE_MODES.map(([value, label, hint]) => (
              <label key={value} className="flex items-start gap-2 text-sm">
                <RadioGroupItem value={value} className="mt-0.5" />
                <span>
                  {label}
                  {hint && <span className="block text-xs text-text-secondary">{hint}</span>}
                </span>
              </label>
            ))}
          </RadioGroup>
          {imageMode === 'template' && (
            templates.isLoading ? (
              <p className="text-xs text-text-secondary">Loading your templates…</p>
            ) : ready.length === 0 ? (
              <p className="text-xs text-text-secondary">
                You have no finished templates yet. <Link to="/studio" className="text-text-link underline">Make one in Studio</Link>,
                or let Olli design the image.
              </p>
            ) : (
              <div className="space-y-1.5">
                <Label htmlFor="agent-image-template" className="sr-only">Template</Label>
                <select
                  id="agent-image-template"
                  value={templateId}
                  onChange={(e) => setTemplateId(e.target.value)}
                  className="h-9 w-full rounded-md border border-border-subtle bg-transparent px-3 text-sm"
                >
                  <option value="">Choose a template</option>
                  {ready.map((template) => (
                    <option key={template.id} value={template.id}>{template.name}</option>
                  ))}
                </select>
              </div>
            )
          )}
          {imageMode !== 'none' && (
            <p className="text-xs text-text-secondary">
              One image per author, used on each of their posts. Each image uses one AI request.
            </p>
          )}
        </fieldset>
      )}

      <div className="flex items-center justify-between gap-3">
        <p className="text-xs text-muted-foreground">Drafts are saved for you to review. Nothing is posted.</p>
        <Button type="submit" disabled={start.isPending || !goal.trim() || networks.length === 0 || image === null}>
          {start.isPending ? 'Starting…' : 'Write drafts'}
        </Button>
      </div>
    </form>
  )
}
