import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { adminApi } from '@/api/admin'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import type { PromptEval } from '@/types/admin'
import { apiErrorMessage } from '@/utils/apiError'
import {
  STATUS_LABELS, anyRunning, canEvaluate, evalFindings, promptLabel, promptState, versionLabel,
} from '@/utils/promptEvals'

const STATUS_VARIANT: Record<PromptEval['status'], 'default' | 'secondary' | 'destructive' | 'outline'> = {
  running: 'outline',
  passed: 'default',
  accepted: 'secondary',
  failed: 'destructive',
  errored: 'outline',
}

/**
 * Offline evals of the writer prompts. A version released in PostHog reaches
 * the writers only once its eval passes or someone accepts it here.
 */
export function PromptEvalsPanel() {
  const queryClient = useQueryClient()
  const [accepting, setAccepting] = useState<PromptEval | null>(null)
  const { data, isLoading } = useQuery({
    queryKey: ['admin', 'prompt-evals'],
    queryFn: () => adminApi.listPromptEvals(),
    refetchInterval: (query) => (query.state.data && anyRunning(query.state.data.evals) ? 15_000 : false),
  })
  const refresh = () => queryClient.invalidateQueries({ queryKey: ['admin', 'prompt-evals'] })

  const start = useMutation({
    mutationFn: ({ name, version }: { name: string; version: number }) => adminApi.startPromptEval(name, version),
    onSuccess: () => { toast.success('Eval started. It takes a few minutes.'); refresh() },
    onError: (error) => toast.error(apiErrorMessage(error, "The eval couldn't start.")),
  })
  const accept = useMutation({
    mutationFn: (id: string) => adminApi.acceptPromptEval(id),
    onSuccess: () => {
      toast.success('Accepted. The writers get this version within five minutes.')
      setAccepting(null)
      refresh()
    },
    onError: (error) => toast.error(apiErrorMessage(error, "It couldn't be accepted.")),
  })

  if (isLoading || !data) {
    return <div className="flex items-center justify-center h-40"><p className="text-muted-foreground">Loading evals...</p></div>
  }

  return (
    <div className="space-y-6">
      <p className="text-sm text-muted-foreground max-w-3xl">
        A writer prompt version released in PostHog is replayed on recent real briefs next to the version in use, and
        reaches the writers only if it does as well. Evals start on their own within the hour of a release.
      </p>

      <div className="grid gap-4 md:grid-cols-2">
        {data.prompts.map((prompt) => (
          <Card key={prompt.name}>
            <CardHeader className="pb-2">
              <CardTitle className="text-base">{promptLabel(prompt.name)}</CardTitle>
              <p className="text-xs text-muted-foreground font-mono">{prompt.name}</p>
            </CardHeader>
            <CardContent className="space-y-3">
              <p className="text-sm">{promptState(prompt)}</p>
              {canEvaluate(prompt, data.evals) && prompt.released_version !== null && (
                <Button size="sm" variant="outline" disabled={start.isPending}
                        onClick={() => start.mutate({ name: prompt.name, version: prompt.released_version as number })}>
                  Evaluate v{prompt.released_version} now
                </Button>
              )}
            </CardContent>
          </Card>
        ))}
      </div>

      <div className="space-y-3">
        <h2 className="text-lg font-semibold">Evals</h2>
        {data.evals.length === 0 && (
          <Card><CardContent className="p-6 text-sm text-muted-foreground">No evals yet.</CardContent></Card>
        )}
        {data.evals.map((e) => (
          <Card key={e.id}>
            <CardContent className="p-4 space-y-2">
              <div className="flex flex-wrap items-center gap-2">
                <span className="font-medium">{promptLabel(e.prompt_name)} v{e.version}</span>
                <span className="text-sm text-muted-foreground">against {versionLabel(e.baseline_version)}</span>
                <Badge variant={STATUS_VARIANT[e.status]}>{STATUS_LABELS[e.status]}</Badge>
                <span className="ml-auto text-xs text-muted-foreground">{evalMeta(e)}</span>
              </div>
              <ul className="text-sm space-y-0.5">
                {evalFindings(e).map((line) => <li key={line}>{line}</li>)}
              </ul>
              {e.status === 'failed' && (e.summary.reasons ?? []).length > 0 && (
                <ul className="text-sm text-destructive space-y-0.5">
                  {(e.summary.reasons ?? []).map((reason) => <li key={reason}>{reason}</li>)}
                </ul>
              )}
              {e.status === 'accepted' && e.accepted_by && (
                <p className="text-xs text-muted-foreground">Accepted by {e.accepted_by}.</p>
              )}
              {e.status === 'failed' && (
                <Button size="sm" variant="outline" onClick={() => setAccepting(e)}>Accept anyway</Button>
              )}
            </CardContent>
          </Card>
        ))}
      </div>

      <ConfirmDialog
        open={accepting !== null}
        onOpenChange={(open) => { if (!open) setAccepting(null) }}
        title={accepting ? 'Use ' + promptLabel(accepting.prompt_name) + ' v' + accepting.version + ' anyway?' : ''}
        description="It failed its eval. Accepting it sends it to every workspace's writer agents within five minutes, until another version is approved."
        confirmLabel="Accept anyway"
        loading={accept.isPending}
        onConfirm={() => accepting && accept.mutate(accepting.id)}
      />
    </div>
  )
}

function evalMeta(e: PromptEval): string {
  const parts = [new Date(e.created_at).toLocaleString()]
  if (e.cost_usd > 0) parts.push('$' + e.cost_usd.toFixed(2))
  if (e.started_by) parts.push('started by ' + e.started_by)
  return parts.join(' · ')
}
