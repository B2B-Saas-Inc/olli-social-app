import { useState } from 'react'
import type { ReactNode } from 'react'
import toast from 'react-hot-toast'
import { Check, Pencil, Plus, RefreshCw, Trash2, X } from 'lucide-react'
import {
  useAddContextEntry,
  useApproveContextEntry,
  useContextEntries,
  useRefreshInsights,
  useRefreshVoiceCard,
  useRejectContextEntry,
  useRetireContextEntry,
  useReviseContextEntry,
} from '@/hooks/useContextEntries'
import type { ContextEntry, ContextKind } from '@/api/contextEntries'
import { useRole } from '@/hooks/useRole'
import { useAuthStore } from '@/stores/authStore'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Dialog, DialogContent, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { apiErrorMessage } from '@/utils/apiError'

const SECTIONS: { kind: ContextKind; title: string; hint: string }[] = [
  { kind: 'rule', title: 'Rules', hint: 'What to always or never do. Agents follow every one.' },
  { kind: 'voice', title: 'Voice', hint: 'How the brand, and each person, writes.' },
  { kind: 'fact', title: 'Facts', hint: 'What posts may say about the company.' },
  { kind: 'product', title: 'Products', hint: 'What you sell, in your own words.' },
  { kind: 'audience', title: 'Audience', hint: 'Who the posts are for.' },
  { kind: 'insight', title: 'What has worked recently', hint: 'From your post numbers. These expire.' },
]

const ADDABLE: { value: ContextKind; label: string }[] = [
  { value: 'rule', label: 'Rule' },
  { value: 'fact', label: 'Fact' },
  { value: 'product', label: 'Product' },
  { value: 'audience', label: 'Audience' },
  { value: 'voice', label: 'Voice' },
]

function sourceLabel(entry: ContextEntry): string {
  if (entry.source_type === 'setting') return 'From settings'
  if (entry.source_type === 'agent') return entry.status === 'proposed' ? 'Proposed by Olli' : 'Written by Olli'
  return 'Added by a person'
}

/** Add a note, or change one (which keeps the old version in its history). */
function EntryDialog({
  entry,
  isAdmin,
  open,
  onOpenChange,
}: {
  entry: ContextEntry | null
  isAdmin: boolean
  open: boolean
  onOpenChange: (open: boolean) => void
}) {
  const userId = useAuthStore((s) => s.user?.id)
  const add = useAddContextEntry()
  const revise = useReviseContextEntry()
  const [kind, setKind] = useState<ContextKind>(entry?.kind ?? 'rule')
  const [aboutMe, setAboutMe] = useState(!isAdmin)
  const [title, setTitle] = useState(entry?.title ?? '')
  const [body, setBody] = useState(entry?.body ?? '')
  const pending = add.isPending || revise.isPending

  const close = () => onOpenChange(false)
  const onError = (error: unknown) => toast.error(apiErrorMessage(error, 'Could not save the note'))
  const submit = () => {
    if (entry) {
      revise.mutate({ id: entry.id, title, body }, { onSuccess: close, onError })
    } else {
      add.mutate({ kind, title, body, author_id: aboutMe ? userId : null }, { onSuccess: close, onError })
    }
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-lg">
        <DialogHeader>
          <DialogTitle>{entry ? 'Change note' : 'Add a note'}</DialogTitle>
        </DialogHeader>
        <div className="space-y-4 py-2">
          {!entry && (
            <div className="grid grid-cols-2 gap-3">
              <div>
                <Label>Kind</Label>
                <Select value={kind} onValueChange={(v) => setKind(v as ContextKind)}>
                  <SelectTrigger><SelectValue /></SelectTrigger>
                  <SelectContent>
                    {ADDABLE.map((k) => <SelectItem key={k.value} value={k.value}>{k.label}</SelectItem>)}
                  </SelectContent>
                </Select>
              </div>
              <div>
                <Label>About</Label>
                <Select
                  value={aboutMe ? 'me' : 'workspace'}
                  onValueChange={(v) => setAboutMe(v === 'me')}
                  disabled={!isAdmin}
                >
                  <SelectTrigger><SelectValue /></SelectTrigger>
                  <SelectContent>
                    <SelectItem value="workspace">The whole workspace</SelectItem>
                    <SelectItem value="me">Only my posts</SelectItem>
                  </SelectContent>
                </Select>
              </div>
            </div>
          )}
          <div>
            <Label>Title</Label>
            <Input value={title} onChange={(e) => setTitle(e.target.value)} placeholder="e.g. Customer count" />
          </div>
          <div>
            <Label>Note</Label>
            <Textarea
              value={body}
              onChange={(e) => setBody(e.target.value)}
              rows={6}
              className="resize-y"
              placeholder="e.g. We work with over 400 B2B teams. Say 'over 400', never an exact number."
            />
          </div>
        </div>
        <DialogFooter>
          <Button variant="outline" onClick={close}>Cancel</Button>
          <Button onClick={submit} disabled={!body.trim() || pending}>{pending ? 'Saving...' : 'Save'}</Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}

function EntryRow({
  entry,
  canChange,
  onEdit,
  children,
}: {
  entry: ContextEntry
  canChange: boolean
  onEdit?: (entry: ContextEntry) => void
  children?: ReactNode
}) {
  const retire = useRetireContextEntry()
  return (
    <div className="flex items-start justify-between gap-3 rounded-lg border p-4">
      <div className="min-w-0 flex-1">
        <div className="mb-1 flex flex-wrap items-center gap-2">
          {entry.title && <p className="text-sm font-medium">{entry.title}</p>}
          {entry.author_name && entry.kind !== 'voice' && (
            <Badge variant="secondary" className="text-xs">{entry.author_name}</Badge>
          )}
          <span className="text-xs text-muted-foreground">{sourceLabel(entry)}</span>
        </div>
        <p className="whitespace-pre-line text-sm text-muted-foreground">{entry.body}</p>
      </div>
      <div className="flex flex-shrink-0 items-center gap-1">
        {children}
        {canChange && entry.editable && onEdit && (
          <Button variant="ghost" size="icon" className="h-8 w-8" aria-label="Change note" onClick={() => onEdit(entry)}>
            <Pencil className="h-3.5 w-3.5" />
          </Button>
        )}
        {canChange && entry.editable && entry.status !== 'proposed' && (
          <Button
            variant="ghost"
            size="icon"
            className="h-8 w-8 text-muted-foreground hover:text-destructive"
            aria-label="Remove note"
            onClick={() =>
              retire.mutate(entry.id, {
                onSuccess: () => toast.success('Note removed'),
                onError: (e) => toast.error(apiErrorMessage(e, 'Could not remove the note')),
              })
            }
          >
            <Trash2 className="h-3.5 w-3.5" />
          </Button>
        )}
      </div>
    </div>
  )
}

/**
 * What Olli's agents know about the workspace and its people: the notes they
 * read before they write. Shown only where agents are on.
 */
export function AgentContextTab() {
  const { isAdmin } = useRole()
  const userId = useAuthStore((s) => s.user?.id)
  const active = useContextEntries('active')
  const proposed = useContextEntries('proposed', isAdmin)
  const approve = useApproveContextEntry()
  const reject = useRejectContextEntry()
  const refresh = useRefreshVoiceCard()
  const findInsights = useRefreshInsights()
  const [dialog, setDialog] = useState<{ open: boolean; entry: ContextEntry | null }>({ open: false, entry: null })

  if (active.isLoading) return <LoadingSpinner />

  const entries = active.data?.entries ?? []
  const myCard = entries.find((e) => e.kind === 'voice' && e.author_id === userId)
  const canChange = (entry: ContextEntry) => isAdmin || entry.author_id === userId
  const edit = (entry: ContextEntry) => setDialog({ open: true, entry })
  const waiting = proposed.data?.entries ?? []

  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <div className="flex items-start justify-between gap-4">
            <div>
              <CardTitle className="text-lg">What Olli knows</CardTitle>
              <CardDescription className="mt-1">
                Olli&apos;s agents read these notes before they write a post. Notes from Company settings change there.
              </CardDescription>
            </div>
            <Button size="sm" onClick={() => setDialog({ open: true, entry: null })}>
              <Plus className="mr-1 h-4 w-4" />
              Add a note
            </Button>
          </div>
        </CardHeader>
      </Card>

      {isAdmin && waiting.length > 0 && (
        <Card>
          <CardHeader>
            <CardTitle className="text-base">Waiting for your approval</CardTitle>
            <CardDescription>Olli found these in your posts. Agents use them only once approved.</CardDescription>
          </CardHeader>
          <CardContent className="space-y-3">
            {waiting.map((entry) => (
              <EntryRow key={entry.id} entry={entry} canChange onEdit={edit}>
                <Button
                  variant="ghost"
                  size="icon"
                  className="h-8 w-8"
                  aria-label="Approve note"
                  onClick={() => approve.mutate(entry.id, { onSuccess: () => toast.success('Approved') })}
                >
                  <Check className="h-4 w-4" />
                </Button>
                <Button
                  variant="ghost"
                  size="icon"
                  className="h-8 w-8"
                  aria-label="Reject note"
                  onClick={() => reject.mutate(entry.id, { onSuccess: () => toast.success('Rejected') })}
                >
                  <X className="h-4 w-4" />
                </Button>
              </EntryRow>
            ))}
          </CardContent>
        </Card>
      )}

      <Card>
        <CardHeader>
          <div className="flex items-start justify-between gap-4">
            <div>
              <CardTitle className="text-base">Your voice</CardTitle>
              <CardDescription>
                How you write, drawn from your posts and writing samples. Change it if it gets you wrong.
              </CardDescription>
            </div>
            <Button
              variant="outline"
              size="sm"
              disabled={refresh.isPending}
              onClick={() =>
                refresh.mutate(undefined, {
                  onSuccess: () => toast.success('Olli is reading your posts. Your card updates in a few minutes.'),
                  onError: (e) => toast.error(apiErrorMessage(e, 'Could not start')),
                })
              }
            >
              <RefreshCw className="mr-1 h-3.5 w-3.5" />
              Update from my posts
            </Button>
          </div>
        </CardHeader>
        <CardContent>
          {myCard ? (
            <EntryRow entry={myCard} canChange onEdit={edit} />
          ) : (
            <p className="text-sm text-muted-foreground">
              No voice card yet. Olli writes one once you have three posts or writing samples.
            </p>
          )}
        </CardContent>
      </Card>

      {SECTIONS.map(({ kind, title, hint }) => {
        const group = entries.filter((e) => e.kind === kind && e.id !== myCard?.id)
        // Insights always show, so admins can ask for them (phase 5).
        if (group.length === 0 && kind !== 'insight') return null
        return (
          <Card key={kind}>
            <CardHeader>
              <div className="flex items-start justify-between gap-4">
                <div>
                  <CardTitle className="text-base">{title}</CardTitle>
                  <CardDescription>{hint}</CardDescription>
                </div>
                {kind === 'insight' && isAdmin && (
                  <Button
                    variant="outline"
                    size="sm"
                    disabled={findInsights.isPending}
                    onClick={() =>
                      findInsights.mutate(undefined, {
                        onSuccess: () => toast.success('Olli is reading your post numbers. New findings show here in a few minutes.'),
                        onError: (e) => toast.error(apiErrorMessage(e, 'Could not start')),
                      })
                    }
                  >
                    <RefreshCw className="mr-1 h-3.5 w-3.5" />
                    Update from post numbers
                  </Button>
                )}
              </div>
            </CardHeader>
            <CardContent className="space-y-3">
              {group.length === 0 ? (
                <p className="text-sm text-muted-foreground">
                  Nothing yet. Every Monday Olli reads your post numbers and notes what worked, once a network has
                  10 posts with numbers in the last 90 days.
                </p>
              ) : (
                group.map((entry) => (
                  <EntryRow key={entry.id} entry={entry} canChange={canChange(entry)} onEdit={edit} />
                ))
              )}
            </CardContent>
          </Card>
        )
      })}

      {dialog.open && (
        <EntryDialog
          key={dialog.entry?.id ?? 'new'}
          entry={dialog.entry}
          isAdmin={isAdmin}
          open={dialog.open}
          onOpenChange={(open) => setDialog((d) => ({ ...d, open }))}
        />
      )}
    </div>
  )
}
