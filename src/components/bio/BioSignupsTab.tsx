import { useState } from 'react'
import { Download, Loader2, RefreshCw, Trash2 } from 'lucide-react'
import toast from 'react-hot-toast'
import { bioPagesApi } from '@/api/bioPages'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Switch } from '@/components/ui/switch'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import { Textarea } from '@/components/ui/textarea'
import { useBioSignups, useRemoveBioSignup, useResendBioSignup, useTestBioWebhook, useUpdateBioPage } from '@/hooks/useBioPage'
import { BIO_FORM_LIMITS, WEBHOOK_STATUS, webhookProblem, type BioPage, type BioSignup } from '@/lib/bioPages'
import { formatDateTime } from '@/lib/utils'
import { apiErrorMessage } from '@/utils/apiError'
import { CopyButton } from './BioAddressTab'
import type { BioDraft } from './BioDesignTab'

interface BioSignupsTabProps {
  workspaceId: string
  page: BioPage
  draft: BioDraft
  onDraft: (draft: BioDraft) => void
  canEdit: boolean
  isAdmin: boolean
}

export function BioSignupsTab({ workspaceId, page, draft, onDraft, canEdit, isAdmin }: BioSignupsTabProps) {
  return (
    <div className="space-y-6">
      <FormCard workspaceId={workspaceId} page={page} draft={draft} onDraft={onDraft} canEdit={canEdit} />
      {isAdmin ? (
        <>
          <WebhookCard workspaceId={workspaceId} page={page} canEdit={canEdit} />
          <SignupList workspaceId={workspaceId} page={page} />
        </>
      ) : (
        <p className="text-sm text-muted-foreground">Only admins can see the people who sign up, download the list, or set up a webhook.</p>
      )}
    </div>
  )
}

function FormCard({ workspaceId, page, draft, onDraft, canEdit }: Omit<BioSignupsTabProps, 'isAdmin'>) {
  const save = useUpdateBioPage(workspaceId, 'Saved.')
  const form = draft.form
  const saved = page.form
  const dirty = (['enabled', 'heading', 'message', 'button', 'thanks'] as const).some((key) => form[key] !== saved[key])
  const set = (change: Partial<BioDraft['form']>) => onDraft({ ...draft, form: { ...form, ...change } })

  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-base">Email sign-up form</CardTitle>
        <CardDescription>
          Asks visitors for their name and email, under your links. Leave it off if you don't need it.
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-4">
        <div className="flex items-start justify-between gap-4">
          <div>
            <Label htmlFor="bio-form-on">Show the form on my page</Label>
            <p className="mt-0.5 text-xs text-muted-foreground">
              Visitors see a note that their name and email are shared with you. Only collect what you will use, and only send people what they signed up for.
            </p>
          </div>
          <Switch id="bio-form-on" checked={form.enabled} disabled={!canEdit} onCheckedChange={(enabled) => set({ enabled })} className="mt-0.5" />
        </div>
        <div className="space-y-1.5">
          <Label htmlFor="bio-form-heading">Heading</Label>
          <Input id="bio-form-heading" value={form.heading} maxLength={BIO_FORM_LIMITS.heading} disabled={!canEdit} onChange={(e) => set({ heading: e.target.value })} />
        </div>
        <div className="space-y-1.5">
          <Label htmlFor="bio-form-message">Message</Label>
          <Textarea
            id="bio-form-message" rows={3} value={form.message} maxLength={BIO_FORM_LIMITS.message} disabled={!canEdit}
            onChange={(e) => set({ message: e.target.value })}
          />
          <p className="text-xs text-muted-foreground">Say what people get, and how often.</p>
        </div>
        <div className="grid gap-4 sm:grid-cols-2">
          <div className="space-y-1.5">
            <Label htmlFor="bio-form-button">Button</Label>
            <Input id="bio-form-button" value={form.button} maxLength={BIO_FORM_LIMITS.button} disabled={!canEdit} onChange={(e) => set({ button: e.target.value })} />
          </div>
          <div className="space-y-1.5">
            <Label htmlFor="bio-form-thanks">Message after they sign up</Label>
            <Input id="bio-form-thanks" value={form.thanks} maxLength={BIO_FORM_LIMITS.thanks} disabled={!canEdit} onChange={(e) => set({ thanks: e.target.value })} />
          </div>
        </div>
        {page.status !== 'published' && form.enabled && (
          <p className="text-xs text-muted-foreground">The form shows once the page is published.</p>
        )}
        {canEdit && (
          <div className="flex items-center gap-2">
            <Button
              disabled={!dirty || save.isPending}
              onClick={() => save.mutate({ form: { enabled: form.enabled, heading: form.heading, message: form.message, button: form.button, thanks: form.thanks } })}
            >
              {save.isPending && <Loader2 className="mr-1.5 h-4 w-4 animate-spin" />}Save
            </Button>
            {dirty && (
              <Button variant="ghost" onClick={() => onDraft({ ...draft, form: { enabled: saved.enabled, heading: saved.heading, message: saved.message, button: saved.button, thanks: saved.thanks } })}>
                Undo changes
              </Button>
            )}
          </div>
        )}
      </CardContent>
    </Card>
  )
}

function WebhookCard({ workspaceId, page, canEdit }: { workspaceId: string; page: BioPage; canEdit: boolean }) {
  const save = useUpdateBioPage(workspaceId)
  const test = useTestBioWebhook(workspaceId)
  const saved = page.form.webhook_url ?? ''
  const [url, setUrl] = useState(saved)
  const [rotating, setRotating] = useState(false)
  const problem = webhookProblem(url)
  const changed = url.trim() !== saved
  const secret = page.form.webhook_secret ?? ''

  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-base">Send each sign-up to a webhook</CardTitle>
        <CardDescription>
          Olli sends a POST with the name, email and time to your address as soon as someone signs up. Use it with Zapier, Make, your CRM or your own server.
        </CardDescription>
      </CardHeader>
      <CardContent className="space-y-4">
        <div className="space-y-1.5">
          <Label htmlFor="bio-webhook-url">Webhook address</Label>
          <Input
            id="bio-webhook-url" type="url" inputMode="url" placeholder="https://" value={url} disabled={!canEdit} autoCapitalize="none" spellCheck={false}
            aria-invalid={!!problem} aria-describedby="bio-webhook-help" onChange={(e) => setUrl(e.target.value)}
          />
          <p id="bio-webhook-help" className={problem ? 'text-xs text-destructive' : 'text-xs text-muted-foreground'} aria-live="polite">
            {problem ?? 'Must be a public https address. Leave it empty to turn the webhook off.'}
          </p>
        </div>
        {canEdit && (
          <div className="flex flex-wrap items-center gap-2">
            <Button disabled={!changed || !!problem || save.isPending} onClick={() => save.mutate({ form: { webhook_url: url.trim() } }, { onSuccess: () => toast.success(url.trim() ? 'Webhook saved.' : 'Webhook turned off.') })}>
              {save.isPending && <Loader2 className="mr-1.5 h-4 w-4 animate-spin" />}Save address
            </Button>
            <Button variant="outline" disabled={!saved || changed || test.isPending} onClick={() => test.mutate()}>
              {test.isPending && <Loader2 className="mr-1.5 h-4 w-4 animate-spin" />}Send a test
            </Button>
          </div>
        )}
        {saved && (
          <div className="space-y-2 rounded-md border p-3">
            <div className="flex flex-wrap items-center justify-between gap-2">
              <div>
                <p className="text-sm font-medium">Signing secret</p>
                <p className="text-xs text-muted-foreground">Check the signature on each request to be sure it came from Olli.</p>
              </div>
              <div className="flex gap-2">
                <CopyButton text={secret} label="the signing secret" />
                {canEdit && <Button type="button" variant="outline" size="sm" onClick={() => setRotating(true)}>Make a new one</Button>}
              </div>
            </div>
            <code className="block break-all rounded bg-muted px-2 py-1 text-xs">{secret.slice(0, 12)}{'•'.repeat(24)}</code>
            <p className="text-xs text-muted-foreground">
              Each request has <code>X-Olli-Timestamp</code> and <code>X-Olli-Signature</code>: <code>sha256=</code> and the HMAC-SHA256 of <code>timestamp.body</code> using the secret.
              A request that doesn't get a 2xx answer is tried again over the next few hours.
            </p>
          </div>
        )}
      </CardContent>
      <ConfirmDialog
        open={rotating}
        onOpenChange={setRotating}
        title="Make a new signing secret?"
        description="The old secret stops working at once. Update your receiver with the new one, or it will reject Olli's requests."
        confirmLabel="Make a new secret"
        variant="default"
        loading={save.isPending}
        onConfirm={() => save.mutate({ form: { rotate_secret: true } }, { onSuccess: () => { setRotating(false); toast.success('New secret ready to copy.') } })}
      />
    </Card>
  )
}

function SignupList({ workspaceId, page }: { workspaceId: string; page: BioPage }) {
  const [number, setNumber] = useState(1)
  const [removing, setRemoving] = useState<BioSignup | null>(null)
  const [downloading, setDownloading] = useState(false)
  const query = useBioSignups(workspaceId, number, true)
  const remove = useRemoveBioSignup(workspaceId)
  const resend = useResendBioSignup(workspaceId)
  const hasWebhook = !!page.form.webhook_url
  const total = query.data?.meta.total ?? page.form.signups_count ?? 0

  const download = async () => {
    setDownloading(true)
    try {
      const blob = await bioPagesApi.exportSignups(workspaceId)
      const url = URL.createObjectURL(blob)
      const link = document.createElement('a')
      link.href = url
      link.download = `signups-${page.handle}-${new Date().toISOString().slice(0, 10)}.csv`
      link.click()
      URL.revokeObjectURL(url)
    } catch (error) {
      toast.error(apiErrorMessage(error, 'The list could not be downloaded.'))
    } finally {
      setDownloading(false)
    }
  }

  return (
    <Card>
      <CardHeader className="flex flex-row items-start justify-between gap-3 space-y-0">
        <div>
          <CardTitle className="text-base">People who signed up</CardTitle>
          <CardDescription>{total === 1 ? '1 person' : `${total.toLocaleString()} people`}. Names and emails are personal data: keep the list safe.</CardDescription>
        </div>
        <Button variant="outline" size="sm" disabled={total === 0 || downloading} onClick={download}>
          {downloading ? <Loader2 className="mr-1.5 h-4 w-4 animate-spin" /> : <Download className="mr-1.5 h-4 w-4" />}Download CSV
        </Button>
      </CardHeader>
      <CardContent>
        {query.isLoading ? (
          <LoadingSpinner />
        ) : query.isError ? (
          <p className="text-sm text-destructive" role="alert">The list could not be loaded.</p>
        ) : query.data && query.data.data.length === 0 ? (
          <p className="text-sm text-muted-foreground">No one yet. Turn the form on and publish the page; sign-ups show up here.</p>
        ) : (
          query.data && (
            <>
              <Table>
                <TableHeader>
                  <TableRow>
                    <TableHead>Name</TableHead>
                    <TableHead>Email</TableHead>
                    <TableHead>When</TableHead>
                    {hasWebhook && <TableHead>Webhook</TableHead>}
                    <TableHead className="w-28"><span className="sr-only">Actions</span></TableHead>
                  </TableRow>
                </TableHeader>
                <TableBody>
                  {query.data.data.map((signup) => {
                    const status = signup.webhook_status ? WEBHOOK_STATUS[signup.webhook_status] : null
                    return (
                      <TableRow key={signup.id}>
                        <TableCell className="max-w-[10rem] truncate font-medium">{signup.name}</TableCell>
                        <TableCell className="max-w-[14rem] truncate">{signup.email}</TableCell>
                        <TableCell className="whitespace-nowrap text-muted-foreground">{formatDateTime(signup.created_at)}</TableCell>
                        {hasWebhook && (
                          <TableCell>
                            {status ? <Badge variant={status.variant} className="whitespace-nowrap" title={signup.webhook_error ?? undefined}>{status.label}</Badge> : <span className="text-muted-foreground">—</span>}
                          </TableCell>
                        )}
                        <TableCell className="whitespace-nowrap text-right">
                          {hasWebhook && signup.webhook_status === 'failed' && (
                            <Button variant="ghost" size="icon" aria-label={`Send ${signup.email} to the webhook again`} disabled={resend.isPending} onClick={() => resend.mutate(signup.id)}>
                              <RefreshCw className="h-4 w-4" />
                            </Button>
                          )}
                          <Button variant="ghost" size="icon" aria-label={`Remove ${signup.email}`} onClick={() => setRemoving(signup)}>
                            <Trash2 className="h-4 w-4" />
                          </Button>
                        </TableCell>
                      </TableRow>
                    )
                  })}
                </TableBody>
              </Table>
              {(number > 1 || query.data.meta.has_more) && (
                <div className="mt-3 flex items-center justify-between">
                  <Button variant="outline" size="sm" disabled={number === 1} onClick={() => setNumber(number - 1)}>Newer</Button>
                  <span className="text-xs text-muted-foreground">Page {number}</span>
                  <Button variant="outline" size="sm" disabled={!query.data.meta.has_more} onClick={() => setNumber(number + 1)}>Older</Button>
                </div>
              )}
            </>
          )
        )}
      </CardContent>
      <ConfirmDialog
        open={!!removing}
        onOpenChange={(open) => { if (!open) setRemoving(null) }}
        title="Remove from the list?"
        description={removing ? `${removing.name} (${removing.email}) will be deleted. This can't be undone.` : ''}
        confirmLabel="Remove"
        loading={remove.isPending}
        onConfirm={() => {
          if (!removing) return
          remove.mutate(removing.id, { onSuccess: () => { setRemoving(null); if (query.data && query.data.data.length === 1 && number > 1) setNumber(number - 1) } })
        }}
      />
    </Card>
  )
}
