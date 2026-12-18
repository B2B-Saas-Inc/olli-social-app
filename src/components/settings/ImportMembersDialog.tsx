import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { ArrowLeft, Search, Slack } from 'lucide-react'
import { memberImportApi, type DirectoryList, type ImportPreview, type ImportSource } from '@/api/memberImport'
import { Dialog, DialogContent, DialogDescription, DialogFooter, DialogHeader, DialogTitle } from '@/components/ui/dialog'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Checkbox } from '@/components/ui/checkbox'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { getInitials } from '@/lib/utils'
import { apiErrorMessage } from '@/utils/apiError'
import { filterPeople, importErrorCode, seatReview, skippedSummary } from '@/utils/memberImport'

type Step = 'source' | 'pick' | 'review'

interface ImportMembersDialogProps {
  open: boolean
  onOpenChange: (open: boolean) => void
  workspaceId: string
  // A Google directory read during sign-in, handed back in the URL.
  googleImportId?: string | null
}

const SOURCE_NAMES: Record<ImportSource, string> = { slack: 'Slack', google: 'Google Workspace' }

function GoogleMark() {
  return (
    <svg className="h-5 w-5" viewBox="0 0 24 24" aria-hidden="true">
      <path d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92a5.06 5.06 0 0 1-2.2 3.32v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.1z" fill="#4285F4" />
      <path d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z" fill="#34A853" />
      <path d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l2.85-2.22.81-.62z" fill="#FBBC05" />
      <path d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z" fill="#EA4335" />
    </svg>
  )
}

export function ImportMembersDialog({ open, onOpenChange, workspaceId, googleImportId }: ImportMembersDialogProps) {
  const queryClient = useQueryClient()
  const [source, setSource] = useState<ImportSource | null>(googleImportId ? 'google' : null)
  const [step, setStep] = useState<Step>(googleImportId ? 'pick' : 'source')
  const [query, setQuery] = useState('')
  const [picked, setPicked] = useState<Set<string>>(new Set())
  const [role, setRole] = useState<'member' | 'admin'>('member')
  const [preview, setPreview] = useState<ImportPreview | null>(null)
  const [notice, setNotice] = useState<string | null>(null)

  useEffect(() => {
    if (googleImportId) {
      setSource('google')
      setStep('pick')
    }
  }, [googleImportId])

  const directory = useQuery<DirectoryList>({
    queryKey: ['member-import', workspaceId, source, googleImportId],
    queryFn: () => (source === 'google'
      ? memberImportApi.google(workspaceId, googleImportId as string)
      : memberImportApi.slack(workspaceId)),
    enabled: open && step !== 'source' && (source === 'slack' || (source === 'google' && !!googleImportId)),
    staleTime: 5 * 60 * 1000,
    retry: false,
  })

  const people = useMemo(() => directory.data?.people ?? [], [directory.data])
  const shown = useMemo(() => filterPeople(people, query), [people, query])
  const allShownPicked = shown.length > 0 && shown.every((person) => picked.has(person.email))

  const reset = () => {
    setSource(null)
    setStep('source')
    setQuery('')
    setPicked(new Set())
    setRole('member')
    setPreview(null)
    setNotice(null)
  }

  const close = (next: boolean) => {
    onOpenChange(next)
    if (!next) reset()
  }

  const googleSignIn = useMutation({
    mutationFn: () => memberImportApi.googleAuthorizeUrl(workspaceId),
    onSuccess: (url) => { window.location.href = url },
    onError: (error) => toast.error(apiErrorMessage(error, 'Could not start the Google sign-in.')),
  })

  const previewMutation = useMutation({
    mutationFn: () => memberImportApi.preview(workspaceId, [...picked]),
    onSuccess: (data) => {
      setPreview(data)
      setStep('review')
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'Could not work out the seats needed.')),
  })

  const confirmMutation = useMutation({
    mutationFn: () => memberImportApi.confirm(workspaceId, {
      source: source as ImportSource,
      emails: preview?.people.invitable ?? [],
      role,
      quantity: preview?.billing?.quantity,
      proration_date: preview?.billing?.proration_date,
    }),
    onSuccess: ({ invited }) => {
      queryClient.invalidateQueries({ queryKey: ['invitations', workspaceId] })
      queryClient.invalidateQueries({ queryKey: ['billing', workspaceId] })
      toast.success(`Invited ${invited.length} ${invited.length === 1 ? 'person' : 'people'}.`)
      close(false)
    },
    onError: (error) => {
      // Someone joined, or the preview went stale: price it again before charging.
      if (importErrorCode(error) === 'QUOTE_CHANGED') {
        setNotice(`${apiErrorMessage(error, 'The price changed.')} The figures below are up to date.`)
        previewMutation.mutate()
        return
      }
      setNotice(apiErrorMessage(error, 'The import failed. No one was invited.'))
    },
  })

  const choose = (next: ImportSource) => {
    setSource(next)
    if (next === 'google') {
      googleSignIn.mutate()
    } else {
      setStep('pick')
    }
  }

  const toggle = (email: string, on: boolean) => {
    setPicked((current) => {
      const next = new Set(current)
      if (on) next.add(email)
      else next.delete(email)
      return next
    })
  }

  const toggleAllShown = (on: boolean) => {
    setPicked((current) => {
      const next = new Set(current)
      shown.forEach((person) => (on ? next.add(person.email) : next.delete(person.email)))
      return next
    })
  }

  const review = preview ? seatReview(preview) : null
  const busy = previewMutation.isPending || confirmMutation.isPending

  return (
    <Dialog open={open} onOpenChange={close}>
      <DialogContent className="sm:max-w-lg">
        {step === 'source' && (
          <>
            <DialogHeader>
              <DialogTitle>Import team members</DialogTitle>
              <DialogDescription>
                Pick people from your company directory. Each gets the usual invitation email.
              </DialogDescription>
            </DialogHeader>
            <div className="grid gap-3">
              <button
                type="button"
                onClick={() => choose('slack')}
                className="flex items-start gap-3 rounded-lg border p-4 text-left transition-colors hover:bg-muted focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring"
              >
                <Slack className="mt-0.5 h-5 w-5 shrink-0" aria-hidden="true" />
                <span>
                  <span className="block font-medium">Slack</span>
                  <span className="block text-sm text-muted-foreground">
                    Members of the Slack workspace connected to Olli. Guests and bots are left out.
                  </span>
                </span>
              </button>
              <button
                type="button"
                onClick={() => choose('google')}
                disabled={googleSignIn.isPending}
                className="flex items-start gap-3 rounded-lg border p-4 text-left transition-colors hover:bg-muted focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-60"
              >
                <span className="mt-0.5 shrink-0"><GoogleMark /></span>
                <span>
                  <span className="block font-medium">
                    {googleSignIn.isPending ? 'Opening Google…' : 'Google Workspace'}
                  </span>
                  <span className="block text-sm text-muted-foreground">
                    Sign in to Google to read your directory once. Olli doesn’t keep the access.
                  </span>
                </span>
              </button>
            </div>
          </>
        )}

        {step === 'pick' && source && (
          <>
            <DialogHeader>
              <DialogTitle>Choose who to invite</DialogTitle>
              <DialogDescription>From {SOURCE_NAMES[source]}.</DialogDescription>
            </DialogHeader>

            {directory.isLoading ? (
              <LoadingSpinner />
            ) : directory.isError ? (
              <div className="space-y-3">
                <p className="text-sm text-destructive" role="alert">
                  {apiErrorMessage(directory.error, `Could not read ${SOURCE_NAMES[source]}.`)}
                </p>
                {importErrorCode(directory.error) === 'SLACK_NOT_CONNECTED' && (
                  <Link to="?tab=integrations" onClick={() => close(false)} className="text-sm text-text-link underline-offset-4 hover:underline">
                    Go to Integrations
                  </Link>
                )}
              </div>
            ) : (
              <div className="space-y-3">
                <div className="relative">
                  <Search className="pointer-events-none absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" aria-hidden="true" />
                  <Input
                    value={query}
                    onChange={(event) => setQuery(event.target.value)}
                    placeholder="Search by name or email"
                    aria-label="Search people"
                    className="pl-9"
                  />
                </div>

                {people.length === 0 ? (
                  <p className="py-6 text-center text-sm text-muted-foreground">
                    Everyone in {SOURCE_NAMES[source]} is already here.
                  </p>
                ) : (
                  <>
                    <label className="flex items-center gap-3 px-1 text-sm">
                      <Checkbox
                        checked={allShownPicked}
                        onCheckedChange={(checked) => toggleAllShown(checked === true)}
                        disabled={shown.length === 0}
                      />
                      Select all{query ? ' shown' : ''} ({shown.length})
                    </label>
                    <ul className="max-h-72 divide-y overflow-y-auto rounded-md border">
                      {shown.map((person) => (
                        <li key={person.email}>
                          <label className="flex cursor-pointer items-center gap-3 px-3 py-2 hover:bg-muted/50">
                            <Checkbox
                              checked={picked.has(person.email)}
                              onCheckedChange={(checked) => toggle(person.email, checked === true)}
                            />
                            <Avatar className="h-8 w-8">
                              <AvatarImage src={person.photo_url || undefined} alt="" />
                              <AvatarFallback className="text-xs">{getInitials(person.name)}</AvatarFallback>
                            </Avatar>
                            <span className="min-w-0">
                              <span className="block truncate text-sm font-medium">{person.name}</span>
                              <span className="block truncate text-xs text-muted-foreground">{person.email}</span>
                            </span>
                          </label>
                        </li>
                      ))}
                      {shown.length === 0 && (
                        <li className="px-3 py-6 text-center text-sm text-muted-foreground">No one matches “{query}”.</li>
                      )}
                    </ul>
                  </>
                )}

                {directory.data && (
                  <p className="text-xs text-muted-foreground">
                    {skippedSummary(directory.data.skipped)}
                    {directory.data.truncated && ' Only the first 5,000 people are listed.'}
                  </p>
                )}

                <div className="flex items-center gap-3">
                  <Label htmlFor="import-role" className="shrink-0">Invite as</Label>
                  <Select value={role} onValueChange={(value) => setRole(value as 'member' | 'admin')}>
                    <SelectTrigger id="import-role" className="w-32"><SelectValue /></SelectTrigger>
                    <SelectContent>
                      <SelectItem value="member">Member</SelectItem>
                      <SelectItem value="admin">Admin</SelectItem>
                    </SelectContent>
                  </Select>
                </div>
              </div>
            )}

            <DialogFooter className="gap-2 sm:justify-between">
              <Button variant="ghost" onClick={reset} disabled={busy}>
                <ArrowLeft className="mr-1 h-4 w-4" /> Back
              </Button>
              <Button onClick={() => previewMutation.mutate()} disabled={picked.size === 0 || busy}>
                {previewMutation.isPending ? 'Checking seats…' : `Review ${picked.size || ''}`.trim()}
              </Button>
            </DialogFooter>
          </>
        )}

        {step === 'review' && preview && review && (
          <>
            <DialogHeader>
              <DialogTitle>Review and invite</DialogTitle>
              <DialogDescription>{review.summary}</DialogDescription>
            </DialogHeader>

            <div className="space-y-4">
              {review.detail && <p className="text-sm">{review.detail}</p>}

              {review.lines.length > 0 && (
                <dl className="divide-y rounded-md border text-sm">
                  {review.lines.map((line) => (
                    <div key={line.label} className="flex items-baseline justify-between gap-4 px-3 py-2">
                      <dt className={line.emphasis ? 'font-medium' : 'text-muted-foreground'}>{line.label}</dt>
                      <dd className={`shrink-0 whitespace-nowrap tabular-nums ${line.emphasis ? 'font-semibold' : ''}`}>{line.amount}</dd>
                    </div>
                  ))}
                </dl>
              )}

              {preview.people.skipped.length > 0 && (
                <div className="text-xs text-muted-foreground">
                  <p>Not invited:</p>
                  <ul className="mt-1 list-disc pl-5">
                    {preview.people.skipped.map((entry) => (
                      <li key={entry.email}>{entry.email}: {entry.reason}</li>
                    ))}
                  </ul>
                </div>
              )}

              {notice && <p className="text-sm text-destructive" role="alert">{notice}</p>}

              {preview.seats.refusal && (
                <Link to="?tab=billing" onClick={() => close(false)} className="text-sm text-text-link underline-offset-4 hover:underline">
                  Go to Billing
                </Link>
              )}
            </div>

            <DialogFooter className="gap-2 sm:justify-between">
              <Button variant="ghost" onClick={() => { setStep('pick'); setNotice(null) }} disabled={busy}>
                <ArrowLeft className="mr-1 h-4 w-4" /> Back
              </Button>
              <Button onClick={() => confirmMutation.mutate()} disabled={review.blocked || busy}>
                {confirmMutation.isPending ? 'Working…' : review.confirmLabel}
              </Button>
            </DialogFooter>
          </>
        )}
      </DialogContent>
    </Dialog>
  )
}
