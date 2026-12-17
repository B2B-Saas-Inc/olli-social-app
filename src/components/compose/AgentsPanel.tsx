import { useState } from 'react'
import toast from 'react-hot-toast'
import { AgentBriefForm } from '@/components/agents/AgentBriefForm'
import { AgentRunProgress } from '@/components/agents/AgentRunProgress'
import { useWorkspace } from '@/hooks/useWorkspace'
import { draftsApi } from '@/api/drafts'

interface Props {
  onInsert: (content: string, draftId?: string, campaignId?: string) => void
}

/** Compose's "Agents" tab: a brief in, drafts out, each one opened into the editor. */
export function AgentsPanel({ onInsert }: Props) {
  const { workspaceId } = useWorkspace()
  const [runId, setRunId] = useState<string | null>(null)

  const open = async (draftId: string) => {
    try {
      const draft = await draftsApi.get(workspaceId, draftId)
      onInsert(draft.content, draft.id, draft.campaign_id ?? undefined)
    } catch {
      toast.error("That draft couldn't be opened.")
    }
  }

  return (
    <div className="max-w-2xl">
      {runId ? (
        <AgentRunProgress runId={runId} onOpenDraft={open} onReset={() => setRunId(null)} />
      ) : (
        <AgentBriefForm onStarted={(run) => setRunId(run.id)} />
      )}
    </div>
  )
}
