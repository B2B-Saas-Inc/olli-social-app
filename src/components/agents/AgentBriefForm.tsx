import { useState } from 'react'
import toast from 'react-hot-toast'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { useStartAgentRun } from '@/hooks/useAgentRuns'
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
  const start = useStartAgentRun()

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
        {networks.includes('instagram') && (
          <p className="text-xs text-text-secondary">
            Instagram posts need a photo or video: the agents write the caption, and you add the image in the editor.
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

      <div className="flex items-center justify-between gap-3">
        <p className="text-xs text-muted-foreground">Drafts are saved for you to review. Nothing is posted.</p>
        <Button type="submit" disabled={start.isPending || !goal.trim() || networks.length === 0}>
          {start.isPending ? 'Starting…' : 'Write drafts'}
        </Button>
      </div>
    </form>
  )
}
