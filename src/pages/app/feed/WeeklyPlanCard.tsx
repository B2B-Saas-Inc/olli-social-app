import { useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { ChevronDown, SlidersHorizontal } from 'lucide-react'
import { weeklyPlanApi, type WeeklyPlanSettings, type WeeklyPlanView } from '@/api/weeklyPlan'
import type { AgentNetwork } from '@/api/agentRuns'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Label } from '@/components/ui/label'
import { Switch } from '@/components/ui/switch'
import { cn } from '@/lib/utils'
import { useAuthStore } from '@/stores/authStore'
import { PlannedPostRow } from './PlannedPostRow'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { networkName } from '@/lib/social'
import { apiErrorMessage } from '@/utils/apiError'
import { nextPlanLabel, openPosts, planHeadline, planInProgress } from '@/utils/weeklyPlan'

const POST_COUNTS = [1, 2, 3, 4, 5]

/**
 * The reader's weekly plan: once a week Olli picks a few posts for them and drafts each one,
 * and the drafts wait in Approvals. Each person turns it on for themselves only, since the
 * posts go out under their name. The settings sit behind "Plan settings"; the posts are a
 * table like the one in Drafts, without the ones the reader turned down.
 */
export function WeeklyPlanCard({ workspaceId }: { workspaceId: string }) {
  const queryClient = useQueryClient()
  const user = useAuthStore((s) => s.user)
  const [settingsOpen, setSettingsOpen] = useState(false)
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

  // A failed refresh keeps the plan already on screen.
  if (!query.data) return null
  const view = query.data
  const { settings, available_platforms: available } = view
  const chosen = settings.platforms.filter((p) => available.includes(p))
  const writingFor = chosen.length > 0 ? chosen : available

  const toggleNetwork = (platform: AgentNetwork, on: boolean) => {
    const next = on ? [...writingFor, platform] : writingFor.filter((p) => p !== platform)
    if (next.length === 0) return
    save.mutate({ platforms: next.length === available.length ? [] : next })
  }

  const posts = view.plan ? openPosts(view.plan) : []
  const showSettings = settings.enabled && available.length > 0
  const panelId = 'weekly-plan-settings'
  const author = { name: user?.display_name ?? user?.full_name ?? null, photoUrl: user?.photo_url ?? null }

  return (
    <section aria-labelledby="weekly-plan" className="space-y-4">
      <div className="flex flex-wrap items-start justify-between gap-x-4 gap-y-3">
        <div className="min-w-0 flex-1 basis-64 space-y-1">
          <h2 id="weekly-plan" className="text-xl font-semibold text-text-primary">Your weekly plan</h2>
          <p className="text-sm text-text-secondary">
            {settings.enabled
              ? `Olli plans your week every Monday and drafts each post. Next plan: ${nextPlanLabel(view.next_plan_at)}.`
              : 'Every Monday morning, Olli can plan a few posts for your week and draft them. They wait in Approvals, and nothing goes out until you approve it.'}
          </p>
        </div>
        <div className="flex shrink-0 items-center gap-3">
          {showSettings && (
            <Button
              variant="ghost"
              size="sm"
              aria-expanded={settingsOpen}
              aria-controls={panelId}
              onClick={() => setSettingsOpen((open) => !open)}
            >
              <SlidersHorizontal className="h-4 w-4" aria-hidden />
              <span className="hidden sm:inline">Plan settings</span>
              <span className="sr-only sm:hidden">Plan settings</span>
              <ChevronDown className={cn('h-4 w-4 transition-transform motion-reduce:transition-none', settingsOpen && 'rotate-180')} aria-hidden />
            </Button>
          )}
          <Switch
            checked={settings.enabled}
            disabled={save.isPending}
            onCheckedChange={(on) => save.mutate({ enabled: on })}
            aria-label="Plan my week"
          />
        </div>
      </div>

      {settings.enabled && available.length === 0 && (
        <p className="text-sm text-text-secondary">
          Connect your own LinkedIn or X account, and Olli can plan posts for it.
        </p>
      )}

      {showSettings && settingsOpen && (
        <div id={panelId} className="flex flex-wrap items-end gap-x-8 gap-y-4 rounded-md bg-surface-muted p-4">
          <div className="space-y-1.5">
            <Label htmlFor="weekly-plan-posts">Posts a week</Label>
            <Select value={String(settings.posts)} onValueChange={(value) => save.mutate({ posts: Number(value) })} disabled={save.isPending}>
              <SelectTrigger id="weekly-plan-posts" className="w-24 bg-surface-raised"><SelectValue /></SelectTrigger>
              <SelectContent>
                {POST_COUNTS.map((n) => <SelectItem key={n} value={String(n)}>{n}</SelectItem>)}
              </SelectContent>
            </Select>
          </div>
          {available.length > 1 && (
            <fieldset className="space-y-1.5">
              <legend className="text-sm font-medium text-text-primary">Networks</legend>
              <div className="flex flex-wrap gap-x-5 gap-y-2">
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
        </div>
      )}

      {settings.enabled && view.can_start && (
        <div>
          <Button variant="outline" size="sm" onClick={() => start.mutate()} disabled={start.isPending}>
            {start.isPending ? 'Starting…' : 'Plan this week now'}
          </Button>
        </div>
      )}

      {view.plan && (
        <div className="space-y-3">
          <p className="text-sm font-medium text-text-primary" aria-live="polite">{planHeadline(view.plan, view.week_of)}</p>
          {posts.length > 0 && (
            <table className="w-full text-sm">
              <caption className="sr-only">Planned posts</caption>
              <thead className="hidden md:table-header-group">
                <tr className="border-b border-border-brand-subtle text-left text-text-secondary">
                  <th scope="col" className="pb-2 pr-6 font-medium">Post</th>
                  <th scope="col" className="w-[130px] pb-2 pr-6 font-medium">Network</th>
                  <th scope="col" className="w-[150px] pb-2 pr-6 font-medium">Status</th>
                  <th scope="col" className="w-[104px] pb-2"><span className="sr-only">Actions</span></th>
                </tr>
              </thead>
              <tbody>
                {posts.map((post) => <PlannedPostRow key={`${post.platform}-${post.angle}-${post.goal}`} post={post} author={author} />)}
              </tbody>
            </table>
          )}
        </div>
      )}
    </section>
  )
}
