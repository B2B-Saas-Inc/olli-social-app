import { useEffect, useState } from 'react'
import { useSearchParams } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { PlusIcon } from '@olli-social/icons/react'
import { automationsApi, type Automation, type AutomationInput, type AutomationRun } from '@/api/automations'
import { SideColumnLayout, SideColumnToggle } from '@/components/layout/SideColumn'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Button } from '@/components/ui/button'
import { Switch } from '@/components/ui/switch'
import { useRole } from '@/hooks/useRole'
import { useWorkspace } from '@/hooks/useWorkspace'
import { cn } from '@/lib/utils'
import { apiErrorMessage } from '@/utils/apiError'
import { lastRunLine, stateSentence } from '@/utils/automations'
import { AutomationForm } from './AutomationForm'
import { RecentRuns } from './RecentRuns'

const NEW = 'new'

export default function AutomationsPage() {
  const { workspaceId, workspace } = useWorkspace()
  const timeZone = workspace?.time_zone
  const { isAdmin } = useRole()
  const queryClient = useQueryClient()
  const [params, setParams] = useSearchParams()
  const [secret, setSecret] = useState<{ id: string; value: string } | null>(null)
  const [deleting, setDeleting] = useState<Automation | null>(null)
  const [announcement, setAnnouncement] = useState('')

  const list = useQuery({
    queryKey: ['automations', workspaceId],
    queryFn: () => automationsApi.list(workspaceId),
    enabled: !!workspaceId,
  })
  const automations = list.data?.automations ?? []
  const overview = list.data?.overview

  const selectedParam = params.get('automation')
  const selected = selectedParam === NEW ? null : automations.find((a) => a.id === selectedParam) ?? automations[0] ?? null
  const creating = selectedParam === NEW || (!list.isLoading && automations.length === 0 && isAdmin)
  const select = (id: string) => setParams((p) => { p.set('automation', id); return p }, { replace: true })

  // A secret is shown once; it goes when another automation is chosen.
  useEffect(() => {
    if (secret && selected?.id !== secret.id) setSecret(null)
  }, [selected?.id, secret])

  const refresh = () => queryClient.invalidateQueries({ queryKey: ['automations', workspaceId] })
  const failed = (error: unknown) => toast.error(apiErrorMessage(error, 'That did not work. Try again.'))

  const save = useMutation({
    mutationFn: (input: AutomationInput) =>
      creating || !selected ? automationsApi.create(workspaceId, input) : automationsApi.update(workspaceId, selected.id, input),
    onSuccess: ({ automation, webhookSecret, warnings }) => {
      if (webhookSecret) setSecret({ id: automation.id, value: webhookSecret })
      setAnnouncement(warnings[0]?.message ?? 'Saved.')
      if (warnings[0]) toast(warnings[0].message)
      refresh()
      select(automation.id)
    },
    onError: failed,
  })

  const toggle = useMutation({
    mutationFn: ({ automation, on }: { automation: Automation; on: boolean }) => automationsApi.setEnabled(workspaceId, automation.id, on),
    onSuccess: (automation) => {
      setAnnouncement(`${automation.name} is ${automation.enabled ? 'on' : 'off'}.`)
      refresh()
    },
    onError: failed,
  })

  const test = useMutation({
    mutationFn: (automation: Automation) => automationsApi.test(workspaceId, automation.id),
    onSuccess: (run: AutomationRun) => {
      setAnnouncement('Testing. The run appears in Recent runs; its draft goes to Drafts and nothing is scheduled.')
      queryClient.invalidateQueries({ queryKey: ['automation-runs', workspaceId, run.automation_id] })
    },
    onError: failed,
  })

  const rotate = useMutation({
    mutationFn: (automation: Automation) => automationsApi.rotateSecret(workspaceId, automation.id),
    onSuccess: ({ automation, webhookSecret }) => {
      if (webhookSecret) setSecret({ id: automation.id, value: webhookSecret })
      refresh()
    },
    onError: failed,
  })

  const remove = useMutation({
    mutationFn: (automation: Automation) => automationsApi.remove(workspaceId, automation.id),
    onSuccess: () => {
      setDeleting(null)
      setAnnouncement('Deleted.')
      setParams((p) => { p.delete('automation'); return p }, { replace: true })
      refresh()
    },
    onError: failed,
  })

  const formAutomation = creating ? null : selected

  return (
    <div className="space-y-8">
      <header className="flex flex-wrap items-start justify-between gap-4">
        <div>
          <h1 className="text-3xl font-semibold text-text-primary">Automations</h1>
          <p className="mt-1 text-text-secondary">
            {overview ? stateSentence(overview.total, overview.enabled, overview.runs_this_month) : 'Turn new items into scheduled posts.'}
          </p>
        </div>
        <div className="flex items-center gap-2">
          <SideColumnToggle page="automations" />
          {isAdmin && (
            <Button variant="outline" onClick={() => select(NEW)} aria-pressed={creating}>
              <PlusIcon size={16} aria-hidden /> New automation
            </Button>
          )}
        </div>
      </header>

      <p role="status" aria-live="polite" className="sr-only">{announcement}</p>

      {automations.length > 0 && (
        <ul aria-label="Automations" className="border-y border-border-default">
          {automations.map((a) => {
            const current = !creating && selected?.id === a.id
            return (
              <li key={a.id} className={cn('relative flex flex-wrap items-center gap-4 border-b border-border-default px-3 py-4 last:border-b-0',
                current && 'bg-fill-brand-subtle shadow-[inset_2px_0_0_var(--olli-color-fill-brand)]')}>
                <button type="button" onClick={() => select(a.id)} aria-current={current || undefined}
                  className="min-w-[min(100%,20rem)] flex-1 text-start focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-focus-ring">
                  <span className="block font-semibold text-text-primary">{a.name}</span>
                  <span className="mt-0.5 block text-sm text-text-secondary">{a.summary}</span>
                  {a.problems.length > 0 && <span className="mt-0.5 block text-sm text-text-secondary">Not ready: {a.problems[0]}</span>}
                </button>
                <span className="text-sm text-text-secondary">{lastRunLine(a.last_run_at, a.run_count, timeZone)}</span>
                <label className="flex items-center gap-2 text-sm text-text-primary">
                  <Switch checked={a.enabled} aria-label={`${a.name}: ${a.enabled ? 'on' : 'off'}`}
                    disabled={!isAdmin || toggle.isPending || (!a.enabled && a.problems.length > 0)}
                    title={!a.enabled && a.problems.length > 0 ? a.problems[0] : undefined}
                    onCheckedChange={(on) => toggle.mutate({ automation: a, on })} />
                  <span className="w-7">{a.enabled ? 'On' : 'Off'}</span>
                </label>
              </li>
            )
          })}
        </ul>
      )}

      {list.isLoading ? (
        <p className="text-text-secondary">Loading automations…</p>
      ) : !creating && !formAutomation ? (
        <p className="rounded-lg border border-dashed border-border-default p-8 text-center text-text-secondary">
          No automations yet. An admin can set one up to turn new blog posts into scheduled posts.
        </p>
      ) : (
        <SideColumnLayout page="automations" sideLabel="Recent runs" side={
          formAutomation ? <RecentRuns workspaceId={workspaceId} automationId={formAutomation.id} timeZone={timeZone} /> : null
        }>
          <AutomationForm
            key={formAutomation?.id ?? NEW}
            workspaceId={workspaceId}
            automation={formAutomation}
            isAdmin={isAdmin}
            timeZone={timeZone}
            saving={save.isPending}
            testing={test.isPending}
            secret={secret && formAutomation && secret.id === formAutomation.id ? secret.value : null}
            onSave={(input) => save.mutate(input)}
            onTest={() => formAutomation && test.mutate(formAutomation)}
            onRotate={() => formAutomation && rotate.mutate(formAutomation)}
            onDelete={() => formAutomation && setDeleting(formAutomation)}
          />
        </SideColumnLayout>
      )}

      <ConfirmDialog
        open={!!deleting}
        onOpenChange={() => setDeleting(null)}
        title="Delete this automation?"
        description="Its run history goes with it. Posts it has already scheduled stay scheduled."
        confirmLabel="Delete"
        onConfirm={() => deleting && remove.mutate(deleting)}
        loading={remove.isPending}
      />
    </div>
  )
}
