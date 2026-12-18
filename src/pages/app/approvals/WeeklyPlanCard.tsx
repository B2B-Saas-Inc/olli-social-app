import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { weeklyPlanApi, type WeeklyPlanSettings, type WeeklyPlanView } from '@/api/weeklyPlan'
import type { AgentNetwork } from '@/api/agentRuns'
import { Button } from '@/components/ui/button'
import { Card } from '@/components/ui/card'
import { Checkbox } from '@/components/ui/checkbox'
import { Label } from '@/components/ui/label'
import { Switch } from '@/components/ui/switch'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { networkName } from '@/lib/social'
import { apiErrorMessage } from '@/utils/apiError'
import { nextPlanLabel, planHeadline, planInProgress, postStateLabel } from '@/utils/weeklyPlan'

const POST_COUNTS = [1, 2, 3, 4, 5]

/**
 * The reader's weekly plan: once a week Olli picks a few posts for them and drafts each one,
 * and the drafts wait in Approvals. Each person turns it on for themselves only, since the
 * posts go out under their name.
 */
export function WeeklyPlanCard({ workspaceId }: { workspaceId: string }) {
  const queryClient = useQueryClient()
  const query = useQuery({
    queryKey: ['weekly-plan', workspaceId],
    queryFn: () => weeklyPlanApi.get(workspaceId),
    enabled: !!workspaceId,
    refetchInterval: (q) => (planInProgress(q.state.data?.plan) ? 5000 : false),
  })

  const settle = (view: WeeklyPlanView) => {
    queryClient.setQueryData(['weekly-plan', workspaceId], view)
    queryClient.invalidateQueries({ queryKey: ['approvals', workspaceId] })
    queryClient.invalidateQueries({ queryKey: ['nav-counts', workspaceId] })
  }
  const save = useMutation({
    mutationFn: (settings: Partial<WeeklyPlanSettings>) => weeklyPlanApi.update(workspaceId, settings),
    onSuccess: settle,
    onError: (error) => toast.error(apiErrorMessage(error, 'Your weekly plan could not be saved.')),
  })
  const start = useMutation({
    mutationFn: () => weeklyPlanApi.start(workspaceId),
    onSuccess: settle,
    onError: (error) => toast.error(apiErrorMessage(error, 'Olli could not start planning.')),
  })

  if (query.isLoading || query.isError || !query.data) return null
  const view = query.data
  const { settings, available_platforms: available } = view
  const chosen = settings.platforms.filter((p) => available.includes(p))
  const writingFor = chosen.length > 0 ? chosen : available

  const toggleNetwork = (platform: AgentNetwork, on: boolean) => {
    const next = on ? [...writingFor, platform] : writingFor.filter((p) => p !== platform)
    if (next.length === 0) return
    save.mutate({ platforms: next.length === available.length ? [] : next })
  }

  return (
    <Card className="mb-10 space-y-5 p-5">
      <div className="flex items-start justify-between gap-6">
        <div className="space-y-1">
          <h2 className="text-base font-semibold text-text-primary">Your weekly plan</h2>
          <p className="text-sm text-text-secondary">
            {settings.enabled
              ? `Every Monday morning Olli plans your week and drafts each post. Next plan: ${nextPlanLabel(view.next_plan_at)}.`
              : 'Every Monday morning, Olli can plan a few posts for your week and draft them. They wait here, and nothing goes out until you approve it.'}
          </p>
        </div>
        <Switch
          checked={settings.enabled}
          disabled={save.isPending}
          onCheckedChange={(on) => save.mutate({ enabled: on })}
          aria-label="Plan my week"
        />
      </div>

      {settings.enabled && available.length === 0 && (
        <p className="text-sm text-text-secondary">
          Connect your own LinkedIn or X account, and Olli can plan posts for it.
        </p>
      )}

      {settings.enabled && available.length > 0 && (
        <div className="flex flex-wrap items-end gap-x-8 gap-y-4">
          <div className="space-y-1.5">
            <Label htmlFor="weekly-plan-posts">Posts a week</Label>
            <Select value={String(settings.posts)} onValueChange={(value) => save.mutate({ posts: Number(value) })} disabled={save.isPending}>
              <SelectTrigger id="weekly-plan-posts" className="w-24"><SelectValue /></SelectTrigger>
              <SelectContent>
                {POST_COUNTS.map((n) => <SelectItem key={n} value={String(n)}>{n}</SelectItem>)}
              </SelectContent>
            </Select>
          </div>
          {available.length > 1 && (
            <fieldset className="space-y-1.5">
              <legend className="text-sm font-medium text-text-primary">Networks</legend>
              <div className="flex gap-5">
                {available.map((platform) => (
                  <label key={platform} className="flex items-center gap-2 text-sm text-text-primary">
                    <Checkbox
                      checked={writingFor.includes(platform)}
                      disabled={save.isPending || (writingFor.length === 1 && writingFor.includes(platform))}
                      onCheckedChange={(on) => toggleNetwork(platform, on === true)}
                    />
                    {networkName(platform)}
                  </label>
                ))}
              </div>
            </fieldset>
          )}
          {view.can_start && (
            <Button variant="outline" size="sm" onClick={() => start.mutate()} disabled={start.isPending}>
              {start.isPending ? 'Starting…' : 'Plan this week now'}
            </Button>
          )}
        </div>
      )}

      {view.plan && (
        <div className="space-y-3 border-t border-border pt-4">
          <p className="text-sm font-medium text-text-primary" aria-live="polite">{planHeadline(view.plan, view.week_of)}</p>
          {view.plan.summary && view.plan.posts.length > 0 && (
            <p className="text-sm text-text-secondary">{view.plan.summary}</p>
          )}
          {view.plan.posts.length > 0 && (
            <ul className="space-y-3">
              {view.plan.posts.map((post, i) => (
                <li key={`${post.platform}-${i}`} className="flex flex-col gap-1 sm:flex-row sm:items-start sm:justify-between sm:gap-4">
                  <div className="min-w-0 space-y-0.5">
                    <p className="text-sm text-text-primary">
                      <span className="text-text-tertiary">{networkName(post.platform)} · </span>{post.goal}
                    </p>
                    {post.state === 'needs_detail' && post.question
                      ? <p className="text-sm text-text-secondary">The writer asked: {post.question}</p>
                      : <p className="text-sm text-text-tertiary">{post.reason}</p>}
                  </div>
                  <span className="text-sm font-medium text-text-secondary sm:shrink-0 sm:font-normal">{postStateLabel(post.state)}</span>
                </li>
              ))}
            </ul>
          )}
        </div>
      )}
    </Card>
  )
}
