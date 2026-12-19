import { useState } from 'react'
import type { AgentBrief } from '@/api/agentRuns'
import { Dialog, DialogContent, DialogDescription, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { AgentBriefForm } from './AgentBriefForm'
import { AgentRunProgress } from './AgentRunProgress'

interface Props {
  open: boolean
  onOpenChange: (open: boolean) => void
  campaignId: string
  defaultGoal: string
}

/** Agents draft posts for a campaign, from its page. The drafts open in Compose. */
export function AgentDraftsDialog({ open, onOpenChange, campaignId, defaultGoal }: Props) {
  const [runId, setRunId] = useState<string | null>(null)
  const [brief, setBrief] = useState<AgentBrief | undefined>()

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-lg">
        <DialogHeader>
          <DialogTitle>Draft with agents</DialogTitle>
          <DialogDescription>
            Agents write a draft for each network you choose, in your voice, using this campaign and what Olli
            knows about your workspace.
          </DialogDescription>
        </DialogHeader>
        {runId ? (
          <AgentRunProgress
            runId={runId}
            onReset={() => { setBrief(undefined); setRunId(null) }}
            onEditBrief={(input) => { setBrief(input); setRunId(null) }}
          />
        ) : (
          <AgentBriefForm
            key={brief ? 'edit' : 'new'}
            campaignId={campaignId}
            defaultGoal={defaultGoal}
            initial={brief}
            onStarted={(run) => { setBrief(undefined); setRunId(run.id) }}
          />
        )}
      </DialogContent>
    </Dialog>
  )
}
