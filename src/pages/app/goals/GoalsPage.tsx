import { useState } from 'react'
import { Link } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { PlusIcon } from '@olli-social/icons/react'
import { goalsApi, type Goal, type GoalInput, type Streak } from '@/api/goals'
import { leaderboardApi } from '@/api/leaderboard'
import { GoalRow, NextActionRow, StreakStrip } from '@/components/goals/GoalPieces'
import { SideColumnLayout, SideColumnToggle } from '@/components/layout/SideColumn'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { useModuleFlag } from '@/hooks/usePlanFeatures'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useAuthStore } from '@/stores/authStore'
import { apiErrorMessage } from '@/utils/apiError'
import { GOAL_KINDS, goalsSentence, periodsFor, weekDaysLeft, type GoalKind, type GoalPeriod } from '@/utils/goals'

const heading = 'border-b border-border-default pb-3 text-lg font-semibold text-text-primary'

export default function GoalsPage() {
  const { workspaceId, workspace } = useWorkspace()
  const timeZone = workspace?.time_zone
  const queryClient = useQueryClient()
  const [adding, setAdding] = useState(false)
  const [announcement, setAnnouncement] = useState('')

  const goals = useQuery({ queryKey: ['goals', workspaceId], queryFn: () => goalsApi.list(workspaceId), enabled: !!workspaceId })
  const streak = useQuery({ queryKey: ['goals', workspaceId, 'streak'], queryFn: () => goalsApi.streak(workspaceId), enabled: !!workspaceId })
  const actions = useQuery({ queryKey: ['goals', workspaceId, 'next-actions'], queryFn: () => goalsApi.nextActions(workspaceId), enabled: !!workspaceId })

  const refresh = () => queryClient.invalidateQueries({ queryKey: ['goals', workspaceId] })
  const failed = (error: unknown) => toast.error(apiErrorMessage(error, 'That did not work. Try again.'))

  const create = useMutation({
    mutationFn: (input: GoalInput) => goalsApi.create(workspaceId, input),
    onSuccess: (goal) => {
      setAdding(false)
      setAnnouncement(`Goal added: ${goal.sentence}.`)
      refresh()
    },
    onError: failed,
  })
  const remove = useMutation({
    mutationFn: (goal: Goal) => goalsApi.remove(workspaceId, goal.id),
    onSuccess: (_, goal) => {
      setAnnouncement(`Goal removed: ${goal.sentence}.`)
      refresh()
    },
    onError: failed,
  })

  const list = goals.data ?? []
  const sentence = goals.isLoading || streak.isLoading ? 'Your goals, streak and what to do next.' : goalsSentence(streak.data, list, weekDaysLeft(new Date(), timeZone))

  return (
    <div className="space-y-8">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <h1 className="text-3xl font-semibold text-text-primary">Goals</h1>
          <p className="mt-1 max-w-[560px] text-text-secondary">{sentence}</p>
        </div>
        <SideColumnToggle page="goals" />
      </header>

      <p role="status" aria-live="polite" className="sr-only">{announcement}</p>

      <SideColumnLayout page="goals" sideLabel="Streak and points" side={
        <div className="space-y-10">
          <StreakBlock streak={streak.data} loading={streak.isLoading} />
          <PointsBlock workspaceId={workspaceId} workspaceName={workspace?.name} />
        </div>
      }>
        <div className="space-y-10">
          <section aria-labelledby="next-for-you">
            <h2 id="next-for-you" className={heading}>Next for you</h2>
            {actions.isLoading ? (
              <p className="py-4 text-sm text-text-secondary">Loading…</p>
            ) : (actions.data ?? []).length === 0 ? (
              <p className="py-4 text-sm text-text-secondary">Nothing to do right now. New suggestions appear as things change.</p>
            ) : (
              <ol className="divide-y divide-border-default border-b border-border-default">
                {actions.data!.map((action, i) => (
                  <NextActionRow key={action.id} action={action} position={i + 1} primary={i === 0} surface="goals" />
                ))}
              </ol>
            )}
          </section>

          <section aria-labelledby="your-goals">
            <div className="flex items-center justify-between gap-4">
              <h2 id="your-goals" className="text-lg font-semibold text-text-primary">Your goals</h2>
              {!adding && (
                <Button variant="ghost" size="sm" className="text-text-link" onClick={() => setAdding(true)} disabled={list.length >= 10}>
                  <PlusIcon size={16} aria-hidden /> Add a goal
                </Button>
              )}
            </div>
            <p className="border-b border-border-default pb-3 pt-2 text-sm text-text-secondary">Only you see these. Meeting one earns no points.</p>
            {adding && <AddGoalForm saving={create.isPending} onSave={(input) => create.mutate(input)} onCancel={() => setAdding(false)} />}
            {goals.isLoading ? (
              <p className="py-4 text-sm text-text-secondary">Loading…</p>
            ) : list.length === 0 && !adding ? (
              <p className="py-4 text-sm text-text-secondary">No goals yet. Add one to see your progress each week or month.</p>
            ) : (
              <ul className="divide-y divide-border-default border-b border-border-default">
                {list.map((goal) => <GoalRow key={goal.id} goal={goal} onRemove={(g) => remove.mutate(g)} />)}
              </ul>
            )}
          </section>
        </div>
      </SideColumnLayout>
    </div>
  )
}

function StreakBlock({ streak, loading }: { streak?: Streak; loading: boolean }) {
  return (
    <section aria-labelledby="streak">
      <h2 id="streak" className="text-lg font-semibold text-text-primary">Streak</h2>
      {loading || !streak ? (
        <p className="py-4 text-sm text-text-secondary">Loading…</p>
      ) : (
        <div className="space-y-4 pt-3">
          <p className="flex items-center gap-4">
            <span className="text-[64px] font-semibold leading-none text-text-primary">{streak.current_weeks}</span>
            <span className="text-text-primary">
              {streak.current_weeks === 1 ? 'week' : 'weeks'} in a row with a post.<br />
              Your longest run is {streak.longest_weeks}.
            </span>
          </p>
          <StreakStrip streak={streak} />
          <p className="text-sm text-text-secondary">{streak.helper}</p>
        </div>
      )}
    </section>
  )
}

// This month's points and rank come from the Leaderboard, the only source of
// points (spec 9.4).
function PointsBlock({ workspaceId, workspaceName }: { workspaceId: string; workspaceName?: string }) {
  const userId = useAuthStore((s) => s.user?.id)
  const leaderboardOn = useModuleFlag('leaderboard')
  const board = useQuery({
    queryKey: ['leaderboard', workspaceId, 'current_month'],
    queryFn: () => leaderboardApi.get(workspaceId, 'current_month'),
    enabled: !!workspaceId && leaderboardOn,
  })
  if (!leaderboardOn) return null
  const entries = board.data ?? []
  const mine = entries.find((e) => e.user.id === userId)
  const row = 'flex items-center justify-between border-b border-border-default py-3 text-text-primary'

  return (
    <section aria-labelledby="points">
      <div className="flex items-center justify-between border-b border-border-default pb-3">
        <h2 id="points" className="text-lg font-semibold text-text-primary">Points</h2>
        <Link to="/leaderboard" className="text-text-link underline underline-offset-4">Leaderboard</Link>
      </div>
      {board.isLoading ? (
        <p className="py-3 text-sm text-text-secondary">Loading…</p>
      ) : (
        <dl>
          <div className={row}><dt>This month</dt><dd className="font-semibold">{(mine?.score ?? 0).toLocaleString()}</dd></div>
          <div className={row}>
            <dt>Rank in {workspaceName ?? 'this workspace'}</dt>
            <dd className="font-semibold">{mine ? `${mine.rank} of ${entries.length}` : 'Not ranked yet'}</dd>
          </div>
        </dl>
      )}
    </section>
  )
}

function AddGoalForm({ saving, onSave, onCancel }: { saving: boolean; onSave: (input: GoalInput) => void; onCancel: () => void }) {
  const [kind, setKind] = useState<GoalKind>('publish_posts')
  const [target, setTarget] = useState('2')
  const [period, setPeriod] = useState<GoalPeriod>('week')
  const periods = periodsFor(kind)
  const number = Number(target)
  const valid = Number.isInteger(number) && number >= 1

  const chooseKind = (value: GoalKind) => {
    setKind(value)
    if (!periodsFor(value).includes(period)) setPeriod('month')
    if (value === 'reach_impressions' && number < 50) setTarget('250')
  }

  return (
    <form className="flex flex-wrap items-end gap-3 border-b border-border-default py-4"
      onSubmit={(e) => { e.preventDefault(); if (valid) onSave({ kind, target: number, period }) }}>
      <div className="space-y-1.5">
        <Label htmlFor="goal-kind">Goal</Label>
        <Select value={kind} onValueChange={(v) => chooseKind(v as GoalKind)}>
          <SelectTrigger id="goal-kind" className="w-[240px]"><SelectValue /></SelectTrigger>
          <SelectContent>{GOAL_KINDS.map((k) => <SelectItem key={k.value} value={k.value}>{k.label}</SelectItem>)}</SelectContent>
        </Select>
      </div>
      <div className="space-y-1.5">
        <Label htmlFor="goal-target">How many</Label>
        <Input id="goal-target" type="number" inputMode="numeric" min={1} className="w-[110px]" value={target}
          onChange={(e) => setTarget(e.target.value)} aria-invalid={!valid} />
      </div>
      <div className="space-y-1.5">
        <Label htmlFor="goal-period">Each</Label>
        <Select value={period} onValueChange={(v) => setPeriod(v as GoalPeriod)} disabled={periods.length === 1}>
          <SelectTrigger id="goal-period" className="w-[120px]"><SelectValue /></SelectTrigger>
          <SelectContent>{periods.map((p) => <SelectItem key={p} value={p}>{p === 'week' ? 'Week' : 'Month'}</SelectItem>)}</SelectContent>
        </Select>
      </div>
      <div className="flex gap-2">
        <Button type="submit" variant="outline" disabled={!valid || saving}>{saving ? 'Adding…' : 'Add goal'}</Button>
        <Button type="button" variant="ghost" onClick={onCancel}>Cancel</Button>
      </div>
    </form>
  )
}
