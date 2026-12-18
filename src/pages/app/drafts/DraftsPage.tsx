import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { PencilIcon, PlusIcon, TrashIcon } from '@olli-social/icons/react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { usePagination } from '@/hooks/usePagination'
import { draftsApi } from '@/api/drafts'
import { automationsApi } from '@/api/automations'
import { useRole } from '@/hooks/useRole'
import { useModuleFlag } from '@/hooks/usePlanFeatures'
import { liveSuggestion, suggestionLine } from '@/utils/scheduleSuggestion'
import { apiErrorMessage } from '@/utils/apiError'
import { draftsSentence } from '@/utils/tabSentences'
import { PageHeader } from '@/components/shared/PageHeader'
import { Pagination } from '@/components/shared/Pagination'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { Button } from '@/components/ui/button'
import { formatDate } from '@/lib/utils'
import { networkName } from '@/lib/social'
import { socialAccountsApi } from '@/api/socialAccounts'
import { useShortLinkSettings } from '@/hooks/useShortLinkSettings'
import { DraftText } from '@/components/drafts/DraftText'
import { displayText } from '@/lib/mentions'
import type { Draft } from '@/types'

// Written by the agents outside an automation: its author approves it in Approvals.
const agentDraft = (draft: Draft) => !!draft.agent_run_id && !draft.automation_run_id

const draftText = (draft: Draft) =>
  displayText(draft.content || Object.values(draft.variants ?? {}).find((v) => v?.content)?.content || '')

export default function DraftsPage() {
  const { workspaceId } = useWorkspace()
  const navigate = useNavigate()
  const queryClient = useQueryClient()
  const { page, goToPage, paginationParams } = usePagination()
  const [deleteId, setDeleteId] = useState<string | null>(null)
  const { isAdmin } = useRole()
  const agentsOn = useModuleFlag('ai-agents')

  const query = useQuery({
    queryKey: ['drafts', workspaceId, paginationParams],
    queryFn: () => draftsApi.list(workspaceId, paginationParams),
    enabled: !!workspaceId,
  })

  const deleteMutation = useMutation({
    mutationFn: (id: string) => draftsApi.destroy(workspaceId, id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['drafts', workspaceId] })
      queryClient.invalidateQueries({ queryKey: ['nav-counts', workspaceId] })
      toast.success('Draft deleted')
      setDeleteId(null)
    },
  })

  // A held automation's draft waits for an admin; approving schedules it (spec 11.5).
  const approveMutation = useMutation({
    mutationFn: (id: string) => automationsApi.approveDraft(workspaceId, id),
    onSuccess: ({ warnings }) => {
      queryClient.invalidateQueries({ queryKey: ['drafts', workspaceId] })
      queryClient.invalidateQueries({ queryKey: ['automations', workspaceId] })
      toast.success(warnings[0]?.message ?? 'Approved and scheduled.')
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'That did not work. Try again.')),
  })

  // The scheduling agent's time shows on the draft once its run finishes.
  const suggestMutation = useMutation({
    mutationFn: (id: string) => draftsApi.suggestTime(workspaceId, id),
    onSuccess: () => {
      toast.success('Olli is finding a time. It shows here in a minute or so.')
      setTimeout(() => queryClient.invalidateQueries({ queryKey: ['drafts', workspaceId] }), 45_000)
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'That did not work. Try again.')),
  })

  // A draft written for every network shows the short link of the first one, as Compose's preview does.
  const settings = useShortLinkSettings(workspaceId)
  const accountsQuery = useQuery({
    queryKey: ['social-accounts', workspaceId],
    queryFn: () => socialAccountsApi.list(workspaceId),
    enabled: !!workspaceId,
  })

  const drafts = query.data?.drafts || []
  const meta = query.data?.meta
  const sentence = query.isLoading || !meta
    ? 'Your saved drafts.'
    : draftsSentence(meta.total_count, meta.scheduled_count ?? drafts.filter((d) => d.scheduled_for).length)

  return (
    <div>
      <PageHeader
        title="Drafts"
        description={sentence}
        action={
          <Button onClick={() => navigate('/compose')}>
            <PlusIcon className="mr-2 h-4 w-4" aria-hidden /> New draft
          </Button>
        }
      />

      {query.isLoading ? (
        <p className="text-text-tertiary">Loading drafts…</p>
      ) : query.isError ? (
        <p className="text-text-secondary">{apiErrorMessage(query.error, 'The drafts could not be loaded.')}</p>
      ) : drafts.length === 0 ? (
        <p className="text-text-secondary">Nothing is saved yet. Write a post in Compose and save it as a draft.</p>
      ) : (
        <>
          <table className="w-full text-sm">
            <caption className="sr-only">Drafts</caption>
            <thead className="hidden md:table-header-group">
              <tr className="border-b border-border-brand-subtle text-left text-text-secondary">
                <th scope="col" className="pb-2 pr-6 font-medium">Draft</th>
                <th scope="col" className="w-[96px] pb-2 pr-6 font-medium">Network</th>
                <th scope="col" className="w-[150px] pb-2 pr-6 font-medium">Created</th>
                <th scope="col" className="w-[110px] pb-2"><span className="sr-only">Actions</span></th>
              </tr>
            </thead>
            <tbody>
              {drafts.map((draft) => {
                const text = draftText(draft)
                const label = text ? text.slice(0, 60) : 'empty draft'
                const suggestion = liveSuggestion(draft.schedule_suggestion)
                return (
                  <tr key={draft.id} className="flex flex-col gap-2 border-b border-border-subtle py-3 md:table-row md:py-0">
                    <td className="md:max-w-0 md:py-3 md:pr-6">
                      <p className="line-clamp-2 break-words text-text-primary">
                        {text
                          ? <DraftText workspaceId={workspaceId} draft={draft} text={text} settings={settings} accounts={accountsQuery.data?.accounts ?? []} />
                          : <span className="text-text-tertiary">No text yet</span>}
                      </p>
                      {draft.approval_state === 'waiting' && (
                        <p className="mt-1 flex items-center gap-1.5 text-text-secondary">
                          <span className="h-2 w-2 rounded-full bg-status-warning-icon" aria-hidden />
                          {agentDraft(draft) ? 'Written by agents. Waiting for its author in Approvals' : "Waiting for an admin's approval"}
                        </p>
                      )}
                      {draft.approval_state === 'rejected' && (
                        <p className="mt-1 text-text-secondary">
                          Turned down{draft.approval_note ? `: ${draft.approval_note}` : '.'}
                        </p>
                      )}
                      {draft.agent_run_id && draft.approval_state !== 'waiting' && (
                        <p className="mt-1 text-text-secondary">Written by agents. Read it before you schedule it.</p>
                      )}
                      {suggestion && (
                        <p className="mt-1 text-text-secondary">
                          <span className="text-text-primary">{suggestionLine(suggestion)}</span> {suggestion.reason}
                        </p>
                      )}
                    </td>
                    <td className="align-top text-text-primary md:py-3 md:pr-6">
                      <span className="md:hidden text-text-secondary">Network: </span>{networkName(draft.platform)}
                    </td>
                    <td className="align-top md:py-3 md:pr-6">
                      <span className="md:hidden text-text-secondary">Created </span>
                      <span className="text-text-primary">{formatDate(draft.created_at)}</span>
                      {draft.scheduled_for && (
                        <span className="block text-text-secondary">Publishes {formatDate(draft.scheduled_for, 'MMM d, h:mm a')}</span>
                      )}
                    </td>
                    <td className="align-top md:py-2.5">
                      <div className="flex items-center gap-1 md:justify-end">
                        {draft.approval_state === 'waiting' && isAdmin && !agentDraft(draft) && (
                          <Button size="sm" variant="outline" onClick={() => approveMutation.mutate(draft.id)} disabled={approveMutation.isPending}>
                            Approve
                          </Button>
                        )}
                        {draft.approval_state === 'waiting' && agentDraft(draft) && (
                          <Button size="sm" variant="outline" onClick={() => navigate('/approvals')} aria-label={`Review in Approvals: ${label}`}>
                            Review
                          </Button>
                        )}
                        {agentsOn && draft.platform && !suggestion && draft.approval_state !== 'waiting' && !draft.newsletter_account_id && (
                          <Button size="sm" variant="ghost" onClick={() => suggestMutation.mutate(draft.id)}
                            disabled={suggestMutation.isPending} aria-label={`Suggest a time: ${label}`}>
                            Suggest a time
                          </Button>
                        )}
                        <Button size="sm" variant="outline" onClick={() => navigate(`/compose?draft=${draft.id}`)} aria-label={`Edit draft: ${label}`}>
                          <PencilIcon className="mr-1.5 h-3.5 w-3.5 md:hidden" aria-hidden />Edit
                        </Button>
                        <Button
                          variant="ghost"
                          size="icon"
                          className="h-11 w-11 text-text-secondary hover:text-status-negative-text md:h-9 md:w-9"
                          onClick={() => setDeleteId(draft.id)}
                          aria-label={`Delete draft: ${label}`}
                        >
                          <TrashIcon className="h-4 w-4" aria-hidden />
                        </Button>
                      </div>
                    </td>
                  </tr>
                )
              })}
            </tbody>
          </table>
          <Pagination meta={meta} page={page} onPageChange={goToPage} />
        </>
      )}

      <ConfirmDialog
        open={!!deleteId}
        onOpenChange={() => setDeleteId(null)}
        title="Delete this draft?"
        description="The draft is deleted for good. This cannot be undone."
        confirmLabel="Delete"
        onConfirm={() => deleteId && deleteMutation.mutate(deleteId)}
        loading={deleteMutation.isPending}
      />
    </div>
  )
}
