import { useEffect, useMemo, useState } from 'react'
import { ExternalLink, Loader2 } from 'lucide-react'
import { bioPagesApi } from '@/api/bioPages'
import { PageHeader } from '@/components/shared/PageHeader'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { BioAddressTab } from '@/components/bio/BioAddressTab'
import { BioAnalyticsTab } from '@/components/bio/BioAnalyticsTab'
import { BioDesignTab, type BioDraft } from '@/components/bio/BioDesignTab'
import { BioLinksTab } from '@/components/bio/BioLinksTab'
import { BioPreview, type BioPreviewTarget } from '@/components/bio/BioPreview'
import { BioSignupsTab } from '@/components/bio/BioSignupsTab'
import { useBioPage, useCreateBioPage, useUpdateBioPage } from '@/hooks/useBioPage'
import { useBrandKit, useLoadBrandFonts } from '@/hooks/useBrandKit'
import { useRole } from '@/hooks/useRole'
import { useWorkspace } from '@/hooks/useWorkspace'
import { handleProblem, type BioPage } from '@/lib/bioPages'

export default function LinkInBioPage() {
  const { workspaceId } = useWorkspace()
  const query = useBioPage(workspaceId)

  if (query.isLoading) return <LoadingSpinner />
  if (query.isError || !query.data) {
    return (
      <div className="mx-auto max-w-3xl">
        <PageHeader title="Link in bio" />
        <p className="text-sm text-destructive" role="alert">The page could not be loaded. Try again in a minute.</p>
      </div>
    )
  }
  const { data: page, domain, suggestion } = query.data
  return page ? (
    <Editor workspaceId={workspaceId} page={page} domain={domain} />
  ) : (
    <Setup workspaceId={workspaceId} suggestion={suggestion} />
  )
}

/** First visit: claim a handle. The page starts as a draft nobody can see. */
function Setup({ workspaceId, suggestion }: { workspaceId: string; suggestion: string | null }) {
  const { workspace } = useWorkspace()
  const { isAdmin } = useRole()
  const create = useCreateBioPage(workspaceId)
  const [handle, setHandle] = useState(suggestion ?? '')
  const [state, setState] = useState<{ available: boolean; message: string | null } | null>(null)
  const normalized = handle.trim().replace(/^@/, '').toLowerCase()
  const local = normalized ? handleProblem(normalized) : null

  useEffect(() => { if (suggestion && !handle) setHandle(suggestion) }, [suggestion, handle])
  useEffect(() => {
    setState(null)
    if (!normalized || local) return
    const timer = setTimeout(() => {
      bioPagesApi.checkHandle(workspaceId, normalized).then(setState).catch(() => setState(null))
    }, 400)
    return () => clearTimeout(timer)
  }, [normalized, local, workspaceId])

  const problem = local ?? (state && !state.available ? state.message : null)

  return (
    <div className="mx-auto max-w-xl">
      <PageHeader title="Link in bio" description="One page for your Instagram, TikTok and LinkedIn bios. Every link on it is counted for you." />
      <Card>
        <CardHeader>
          <CardTitle className="text-base">Choose your address</CardTitle>
          <CardDescription>You can change it later. Until you publish, only your team can see the page.</CardDescription>
        </CardHeader>
        <CardContent>
          {!isAdmin ? (
            <p className="text-sm text-muted-foreground">An admin of {workspace?.name ?? 'this workspace'} makes the page. Once it exists you can see its numbers here.</p>
          ) : (
            <form
              className="space-y-4"
              onSubmit={(event) => {
                event.preventDefault()
                if (!problem) create.mutate({ handle: normalized, display_name: workspace?.name })
              }}
            >
              <div className="space-y-1.5">
                <Label htmlFor="bio-setup-handle">Handle</Label>
                <Input
                  id="bio-setup-handle"
                  value={handle}
                  onChange={(e) => setHandle(e.target.value)}
                  aria-invalid={!!problem}
                  aria-describedby="bio-setup-help"
                  autoCapitalize="none"
                  spellCheck={false}
                  autoFocus
                />
                <p id="bio-setup-help" className={problem ? 'text-xs text-destructive' : 'text-xs text-muted-foreground'} aria-live="polite">
                  {problem ?? (state?.available ? 'That handle is free.' : 'Letters, numbers, - and _. 3 to 30 characters.')}
                </p>
              </div>
              <Button type="submit" disabled={!normalized || !!problem || !state?.available || create.isPending}>
                {create.isPending && <Loader2 className="mr-1.5 h-4 w-4 animate-spin" />}Make my page
              </Button>
            </form>
          )}
        </CardContent>
      </Card>
    </div>
  )
}

const STATUS: Record<BioPage['status'], { label: string; variant: 'default' | 'secondary' | 'destructive' }> = {
  published: { label: 'Live', variant: 'default' },
  draft: { label: 'Draft', variant: 'secondary' },
  disabled: { label: 'Turned off', variant: 'destructive' },
}

function Editor({ workspaceId, page, domain }: { workspaceId: string; page: BioPage; domain: string | null }) {
  const { isAdmin } = useRole()
  const publish = useUpdateBioPage(workspaceId)
  const [draft, setDraft] = useState<BioDraft>(() => draftOf(page))
  const status = STATUS[page.status]
  const canEdit = isAdmin && page.status !== 'disabled'

  const preview = useMemo(() => ({ ...page, ...draft }), [page, draft])
  const kit = useBrandKit(workspaceId, preview.theme.preset === 'brand')
  useLoadBrandFonts(kit.data)
  const [tab, setTab] = useState('links')
  const [reveal, setReveal] = useState<{ id: string; n: number } | null>(null)

  // A click in the preview opens the thing clicked: a link in the Links tab, the picture and name in Design.
  const onSelect = (target: BioPreviewTarget) => {
    if (target.type === 'item') {
      setTab('links')
      setReveal({ id: target.id, n: Date.now() })
    } else if (target.type === 'form') {
      setTab('signups')
    } else {
      setTab('design')
    }
  }

  return (
    <div className="mx-auto max-w-6xl">
      <PageHeader
        title="Link in bio"
        description="One page for your bios. Every link on it is counted for you."
        action={
          <div className="flex items-center gap-2">
            <Badge variant={status.variant}>{status.label}</Badge>
            {page.status === 'published' && page.url && (
              <Button asChild variant="outline" size="sm">
                <a href={page.url} target="_blank" rel="noreferrer"><ExternalLink className="mr-1.5 h-4 w-4" />Open</a>
              </Button>
            )}
            {isAdmin && page.status !== 'disabled' && (
              <Button
                size="sm"
                variant={page.status === 'published' ? 'outline' : 'default'}
                disabled={publish.isPending}
                onClick={() => publish.mutate({ status: page.status === 'published' ? 'draft' : 'published' })}
              >
                {publish.isPending && <Loader2 className="mr-1.5 h-4 w-4 animate-spin" />}
                {page.status === 'published' ? 'Unpublish' : 'Publish'}
              </Button>
            )}
          </div>
        }
      />
      {page.status === 'disabled' && (
        <p className="mb-4 rounded-md border border-destructive/40 bg-destructive/5 p-3 text-sm" role="alert">
          Olli turned this page off{page.disabled_reason ? ` (${page.disabled_reason})` : ''}. Contact support if you think that is a mistake.
        </p>
      )}

      <div className="grid gap-8 lg:grid-cols-[minmax(0,1fr)_340px]">
        <Tabs value={tab} onValueChange={setTab}>
          <TabsList>
            <TabsTrigger value="links">Links</TabsTrigger>
            <TabsTrigger value="design">Design</TabsTrigger>
            <TabsTrigger value="signups">Sign-ups</TabsTrigger>
            <TabsTrigger value="analytics">Numbers</TabsTrigger>
            <TabsTrigger value="address">Address</TabsTrigger>
          </TabsList>
          <TabsContent value="links" className="mt-4"><BioLinksTab workspaceId={workspaceId} page={page} canEdit={canEdit} reveal={reveal} /></TabsContent>
          <TabsContent value="design" className="mt-4">
            <BioDesignTab workspaceId={workspaceId} page={page} draft={draft} onDraft={setDraft} canEdit={canEdit} />
          </TabsContent>
          <TabsContent value="signups" className="mt-4">
            <BioSignupsTab workspaceId={workspaceId} page={page} draft={draft} onDraft={setDraft} canEdit={canEdit} isAdmin={isAdmin} />
          </TabsContent>
          <TabsContent value="analytics" className="mt-4"><BioAnalyticsTab workspaceId={workspaceId} page={page} /></TabsContent>
          <TabsContent value="address" className="mt-4"><BioAddressTab workspaceId={workspaceId} page={page} domain={domain} canEdit={canEdit} /></TabsContent>
        </Tabs>
        <aside aria-label="Preview" className="hidden lg:block">
          <div className="sticky top-6">
            <BioPreview page={preview} onSelect={onSelect} />
            <p className="mt-3 text-center text-xs text-muted-foreground">Select a link, icon or your name to edit it. Your page may look a little different in a browser.</p>
          </div>
        </aside>
      </div>
    </div>
  )
}

function draftOf(page: BioPage): BioDraft {
  const { enabled, heading, message, button, thanks } = page.form
  return {
    display_name: page.display_name, bio: page.bio, theme: page.theme, avatar_url: page.avatar_url, avatar_asset_id: page.avatar_asset_id,
    form: { enabled, heading, message, button, thanks },
  }
}
