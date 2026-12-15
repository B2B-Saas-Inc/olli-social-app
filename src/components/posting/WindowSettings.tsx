import { useEffect, useState } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { Plus, Trash2 } from 'lucide-react'
import toast from 'react-hot-toast'
import { postingWindowsApi, type PostingSettings, type PostingWindow, type PostingWindowInput, type WindowWarning } from '@/api/postingWindows'
import { teamsApi } from '@/api/teams'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { postingWindowsKey } from '@/hooks/usePostingWindows'
import { cn } from '@/lib/utils'
import { apiErrorMessage } from '@/utils/apiError'
import { DAY_SHORT, clock, draftWarnings, fromTimeInput, parseTimes, toTimeInput } from '@/utils/postingWindows'

/** Every network Olli posts to (spec 8.3), in the order the editor lists them. */
const NETWORKS: [string, string][] = [
  ['linkedin', 'LinkedIn'], ['twitter', 'X'], ['facebook', 'Facebook'], ['instagram', 'Instagram'],
  ['threads', 'Threads'], ['bluesky', 'Bluesky'], ['youtube', 'YouTube'],
]

const BLANK: PostingWindowInput = {
  name: 'New window', start_minute: 540, end_minute: 1020, days: [0, 1, 2, 3, 4], timing_mode: 'spread',
  fixed_times: [], max_posts: 3, min_gap_minutes: 60, platforms: ['linkedin'], team_id: null,
}

const selectClass = 'h-9 rounded-md border border-input bg-surface-raised px-2 text-sm'

interface Props {
  workspaceId: string
  workspaceName: string
  windows: PostingWindow[]
  settings: PostingSettings
  isAdmin: boolean
  selectedId: string | null
  onSelect: (id: string | null) => void
}

/** Spec 8.3: the windows list, the editor for the selected one, and the rules across all windows. */
export function WindowSettings({ workspaceId, workspaceName, windows, settings, isAdmin, selectedId, onSelect }: Props) {
  const [adding, setAdding] = useState(false)
  const selected = windows.find((w) => w.id === selectedId) ?? null

  return (
    <aside className="space-y-6" aria-label="Posting windows">
      <section className="space-y-3">
        <div className="flex items-center justify-between">
          <h2 className="text-lg font-semibold">Posting windows</h2>
          {isAdmin && (
            <Button variant="ghost" size="sm" onClick={() => { setAdding(true); onSelect(null) }}>
              <Plus className="mr-1 h-4 w-4" aria-hidden /> Add window
            </Button>
          )}
        </div>
        <p className="text-sm text-text-secondary">
          {isAdmin ? `One set for all of ${workspaceName}. Every connected account follows it.` : 'Posting windows are set by an admin.'}
        </p>
        {windows.length === 0 && <p className="text-sm text-text-secondary">No posting windows are set, so a post can go out at any time.</p>}
        <ul className="divide-y divide-border-subtle border-y border-border-subtle">
          {windows.map((w) => (
            <li key={w.id}>
              <button
                type="button"
                onClick={() => { setAdding(false); onSelect(w.id) }}
                aria-pressed={w.id === selectedId}
                className={cn('w-full px-3 py-3 text-left text-sm', w.id === selectedId && 'border-l-2 border-fill-brand bg-fill-brand-subtle')}
              >
                <span className="block font-semibold">{w.name}</span>
                <span className="block text-text-secondary">{w.sentence}</span>
              </button>
            </li>
          ))}
        </ul>
      </section>

      {isAdmin && (adding || selected) && (
        <WindowEditor
          key={selected?.id ?? 'new'}
          workspaceId={workspaceId}
          window={selected}
          others={windows}
          onSaved={(saved) => { setAdding(false); onSelect(saved.id) }}
          onDeleted={() => { setAdding(false); onSelect(null) }}
        />
      )}

      <AcrossAllWindows workspaceId={workspaceId} settings={settings} isAdmin={isAdmin} />
    </aside>
  )
}

function WindowEditor({ workspaceId, window, others, onSaved, onDeleted }: {
  workspaceId: string
  window: PostingWindow | null
  others: PostingWindow[]
  onSaved: (w: PostingWindow) => void
  onDeleted: () => void
}) {
  const queryClient = useQueryClient()
  const [draft, setDraft] = useState<PostingWindowInput>(() => (window ? {
    name: window.name, start_minute: window.start_minute, end_minute: window.end_minute, days: window.days,
    timing_mode: window.timing_mode, fixed_times: window.fixed_times, max_posts: window.max_posts ?? 3,
    min_gap_minutes: window.min_gap_minutes ?? 60, platforms: window.platforms, team_id: window.team_id,
  } : BLANK))
  const [timesText, setTimesText] = useState(draft.fixed_times.map((t) => clock(t, true)).join(', '))
  const [serverWarnings, setServerWarnings] = useState<WindowWarning[]>([])
  const teams = useQuery({ queryKey: ['teams', workspaceId], queryFn: () => teamsApi.list(workspaceId) })
  const parsedTimes = parseTimes(timesText)
  const set = <K extends keyof PostingWindowInput>(key: K, value: PostingWindowInput[K]) => setDraft((d) => ({ ...d, [key]: value }))

  useEffect(() => { if (parsedTimes) set('fixed_times', parsedTimes) }, [timesText]) // eslint-disable-line react-hooks/exhaustive-deps

  const warnings = draftWarnings({ ...draft, id: window?.id }, others)
  const blocked = warnings.some((w) => w.blocking) || !draft.name.trim() || (draft.timing_mode === 'fixed_times' && !parsedTimes)
  const refresh = () => queryClient.invalidateQueries({ queryKey: postingWindowsKey(workspaceId) })

  const save = useMutation({
    mutationFn: () => (window ? postingWindowsApi.update(workspaceId, window.id, draft) : postingWindowsApi.create(workspaceId, draft)),
    onSuccess: ({ window: saved, warnings: returned }) => {
      setServerWarnings(returned)
      toast.success(`${saved.name} is saved.`)
      refresh()
      queryClient.invalidateQueries({ queryKey: ['posting_slots', workspaceId] })
      onSaved(saved)
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'The window was not saved.')),
  })
  const remove = useMutation({
    mutationFn: () => postingWindowsApi.remove(workspaceId, window!.id),
    onSuccess: () => {
      toast.success('The window is deleted. Posts already scheduled keep their times.')
      refresh()
      queryClient.invalidateQueries({ queryKey: ['posting_slots', workspaceId] })
      onDeleted()
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'The window was not deleted.')),
  })

  const shown = [...warnings.map((w) => w.message), ...serverWarnings.map((w) => w.message).filter((m) => !warnings.some((w) => w.message === m))]

  return (
    <form
      className="space-y-4 border-t border-border-subtle pt-5"
      aria-label={window ? `Edit ${window.name}` : 'New posting window'}
      onSubmit={(e) => { e.preventDefault(); if (!blocked) save.mutate() }}
    >
      <div className="space-y-1.5">
        <Label htmlFor="window-name">Name</Label>
        <Input id="window-name" value={draft.name} maxLength={60} onChange={(e) => set('name', e.target.value)} />
      </div>

      <div className="flex flex-wrap items-center gap-1.5">
        <Label htmlFor="window-from">From</Label>
        <Input id="window-from" type="time" step={900} className="w-28" value={toTimeInput(draft.start_minute)}
          onChange={(e) => { const m = fromTimeInput(e.target.value); if (m !== null) set('start_minute', m) }} />
        <Label htmlFor="window-to">to</Label>
        <Input id="window-to" type="time" step={900} className="w-28" value={toTimeInput(draft.end_minute % 1440)}
          onChange={(e) => { const m = fromTimeInput(e.target.value); if (m !== null) set('end_minute', m === 0 ? 1440 : m) }} />
      </div>

      {shown.length > 0 && (
        <ul className="space-y-1 text-sm" aria-live="polite">
          {shown.map((message) => (
            <li key={message} className={message.startsWith('The end time') ? 'text-destructive' : 'text-status-warning-text'}>{message}</li>
          ))}
        </ul>
      )}

      <fieldset className="flex flex-wrap items-center gap-1.5">
        <legend className="sr-only">Days</legend>
        <span className="mr-1 text-sm">On</span>
        {DAY_SHORT.map((day, i) => {
          const on = draft.days.includes(i)
          return (
            <button key={day} type="button" aria-pressed={on} aria-label={day}
              onClick={() => set('days', on ? draft.days.filter((d) => d !== i) : [...draft.days, i].sort())}
              className={cn('h-9 w-9 rounded-md border text-xs', on ? 'border-fill-brand bg-fill-brand-subtle font-semibold' : 'border-border-default')}>
              {day.slice(0, 2)}
            </button>
          )
        })}
      </fieldset>

      <div className="space-y-1.5">
        <Label htmlFor="window-timing">How posts are timed</Label>
        <select id="window-timing" className={cn(selectClass, 'w-full')} value={draft.timing_mode}
          onChange={(e) => set('timing_mode', e.target.value as PostingWindowInput['timing_mode'])}>
          <option value="fixed_times">Post at set times</option>
          <option value="spread">Spread posts across the window</option>
        </select>
      </div>

      {draft.timing_mode === 'fixed_times' ? (
        <div className="space-y-1.5">
          <Label htmlFor="window-times">Times</Label>
          <Input id="window-times" value={timesText} placeholder="9:30 AM, 11:00 AM" onChange={(e) => setTimesText(e.target.value)}
            aria-invalid={!parsedTimes} aria-describedby="window-times-help" />
          <p id="window-times-help" className={cn('text-xs', parsedTimes ? 'text-text-secondary' : 'text-destructive')}>
            {parsedTimes ? 'Separate times with commas.' : 'Write times like 9:30 AM or 13:45, separated by commas.'}
          </p>
        </div>
      ) : (
        <div className="flex flex-wrap items-center gap-2 text-sm">
          <Label htmlFor="window-max">Up to</Label>
          <Input id="window-max" type="number" min={1} max={20} className="w-20" value={draft.max_posts ?? ''}
            onChange={(e) => set('max_posts', Number(e.target.value) || null)} />
          <span>posts, at least</span>
          <Input id="window-gap" type="number" min={0} max={720} step={15} className="w-20" aria-label="Minutes apart" value={draft.min_gap_minutes ?? ''}
            onChange={(e) => set('min_gap_minutes', e.target.value === '' ? null : Number(e.target.value))} />
          <span>minutes apart</span>
        </div>
      )}

      <fieldset className="space-y-2">
        <legend className="text-sm">Networks that can post in it</legend>
        <div className="grid grid-cols-2 gap-2">
          {NETWORKS.map(([value, label]) => (
            <label key={value} className="flex items-center gap-2 text-sm">
              <Checkbox checked={draft.platforms.includes(value)}
                onCheckedChange={(on) => set('platforms', on ? [...draft.platforms, value] : draft.platforms.filter((p) => p !== value))} />
              {label}
            </label>
          ))}
        </div>
      </fieldset>

      <div className="flex items-center gap-2">
        <Label htmlFor="window-team">Posts from</Label>
        <select id="window-team" className={selectClass} value={draft.team_id ?? ''} onChange={(e) => set('team_id', e.target.value || null)}>
          <option value="">everyone</option>
          {(teams.data ?? []).map((team) => <option key={team.id} value={team.id}>the {team.name} team only</option>)}
        </select>
      </div>

      <div className="flex items-center gap-3">
        <Button type="submit" disabled={blocked || save.isPending}>{save.isPending ? 'Saving…' : 'Save'}</Button>
        {window && (
          <Button type="button" variant="ghost" className="text-destructive" disabled={remove.isPending}
            onClick={() => { if (globalThis.confirm(`Delete ${window.name}? Posts already scheduled keep their times.`)) remove.mutate() }}>
            <Trash2 className="mr-1 h-4 w-4" aria-hidden /> Delete window
          </Button>
        )}
      </div>
    </form>
  )
}

function AcrossAllWindows({ workspaceId, settings, isAdmin }: { workspaceId: string; settings: PostingSettings; isAdmin: boolean }) {
  const queryClient = useQueryClient()
  const [gap, setGap] = useState(String(settings.min_gap_minutes))
  useEffect(() => setGap(String(settings.min_gap_minutes)), [settings.min_gap_minutes])
  const update = useMutation({
    mutationFn: (changes: Partial<PostingSettings>) => postingWindowsApi.updateSettings(workspaceId, changes),
    onSuccess: () => {
      toast.success('The rules are saved.')
      queryClient.invalidateQueries({ queryKey: postingWindowsKey(workspaceId) })
      queryClient.invalidateQueries({ queryKey: ['posting_slots', workspaceId] })
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'The rules were not saved.')),
  })

  if (!isAdmin) {
    const scope = settings.min_gap_scope === 'account' ? 'on the same account' : 'across the whole workspace'
    const policy = { warn: 'anyone can schedule, with a warning', admins_only: 'only admins can schedule', block: 'nobody can schedule' }[settings.outside_window_policy]
    return (
      <section className="space-y-2 border-t border-border-subtle pt-5 text-sm">
        <h3 className="font-semibold">Across all windows</h3>
        <p>Posts are at least {settings.min_gap_minutes} minutes apart, counted {scope}. Outside a window, {policy}.</p>
      </section>
    )
  }

  return (
    <section className="space-y-3 border-t border-border-subtle pt-5 text-sm" aria-label="Across all windows">
      <h3 className="font-semibold">Across all windows</h3>
      <div className="flex flex-wrap items-center gap-2">
        <Label htmlFor="rules-gap">Keep at least</Label>
        <Input id="rules-gap" type="number" min={0} max={720} className="w-20" value={gap} onChange={(e) => setGap(e.target.value)}
          onBlur={() => { const n = Number(gap); if (gap !== '' && n !== settings.min_gap_minutes) update.mutate({ min_gap_minutes: n }) }} />
        <span>minutes between posts</span>
      </div>
      <div className="flex flex-wrap items-center gap-2">
        <Label htmlFor="rules-scope">counted</Label>
        <select id="rules-scope" className={selectClass} value={settings.min_gap_scope}
          onChange={(e) => update.mutate({ min_gap_scope: e.target.value as PostingSettings['min_gap_scope'] })}>
          <option value="account">on the same account</option>
          <option value="workspace">across the whole workspace</option>
        </select>
      </div>
      <div className="space-y-1.5">
        <Label htmlFor="rules-policy">Outside a window</Label>
        <select id="rules-policy" className={cn(selectClass, 'w-full')} value={settings.outside_window_policy}
          onChange={(e) => update.mutate({ outside_window_policy: e.target.value as PostingSettings['outside_window_policy'] })}>
          <option value="warn">anyone can schedule, with a warning</option>
          <option value="admins_only">only admins can schedule</option>
          <option value="block">nobody can schedule</option>
        </select>
      </div>
    </section>
  )
}
