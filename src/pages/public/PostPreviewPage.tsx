import { useEffect } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { postPreviewsApi } from '@/api/postPreviews'
import { PostPreview } from '@/components/social/PostPreview'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Button } from '@/components/ui/button'
import { trackEvent } from '@/lib/posthog'
import { networkName } from '@/lib/social'
import { useAuthStore } from '@/stores/authStore'

const MARKETING_URL = 'https://ollisocial.com'

function when(preview: { status?: string; scheduled_for?: string | null; published_at?: string | null }): string | null {
  const at = preview.published_at ?? preview.scheduled_for
  if (!at) return null
  const date = new Date(at)
  const label = new Intl.DateTimeFormat(undefined, { weekday: 'short', month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' }).format(date)
  return preview.published_at ? `Posted ${label}` : `Scheduled for ${label}`
}

/**
 * /p/:token: a post shared for review, open to anyone with the link. It shows the post
 * and nothing else from its workspace. A signed-in member of that workspace goes
 * straight to the post in the Calendar instead.
 */
export default function PostPreviewPage() {
  const { token = '' } = useParams()
  const navigate = useNavigate()
  const signedIn = useAuthStore((s) => s.isAuthenticated)

  const resolve = useQuery({
    queryKey: ['post-preview-resolve', token],
    queryFn: () => postPreviewsApi.resolve(token),
    enabled: signedIn && !!token,
    retry: false,
  })
  // A member is sent on; anyone else (or a member of another workspace) sees the preview.
  const showPreview = !!token && (!signedIn || resolve.isError)
  const shared = useQuery({
    queryKey: ['post-preview', token],
    queryFn: () => postPreviewsApi.shared(token),
    enabled: showPreview,
    retry: false,
  })

  useEffect(() => {
    if (!resolve.data) return
    const params = new URLSearchParams({ workspace: resolve.data.workspace_id })
    navigate(`/calendar/${resolve.data.calendar_event_id}?${params}`, { replace: true })
  }, [resolve.data, navigate])

  useEffect(() => {
    document.title = shared.data ? `Post preview on ${networkName(shared.data.platform)} | Olli Social` : 'Post preview | Olli Social'
  }, [shared.data])

  useEffect(() => {
    if (shared.data) trackEvent('post_preview_viewed', { platform: shared.data.platform, signed_in: signedIn })
  }, [shared.data, signedIn])

  const tryOlli = () => trackEvent('post_preview_cta_clicked', { platform: shared.data?.platform ?? null })

  return (
    <div className="flex min-h-screen flex-col bg-surface-canvas text-text-primary">
      <header className="border-b border-border-subtle bg-surface-raised">
        <div className="mx-auto flex max-w-5xl items-center gap-3 px-4 py-3">
          <a href={MARKETING_URL} className="flex items-center gap-2 font-semibold">
            <img src="/logo.png" alt="" className="h-7 w-7" />
            Olli Social
          </a>
          <Button asChild size="sm" className="ml-auto">
            <Link to="/signup?ref=post_preview" onClick={tryOlli}>Try Olli Social</Link>
          </Button>
        </div>
      </header>

      <main className="mx-auto grid w-full max-w-5xl flex-1 gap-8 px-4 py-8 md:grid-cols-[minmax(0,1fr)_18rem] md:py-12">
        {resolve.isLoading || (showPreview && shared.isPending) || resolve.data ? (
          <div className="md:col-span-2"><LoadingSpinner /></div>
        ) : shared.isError || !shared.data ? (
          <section className="mx-auto max-w-md space-y-3 py-16 text-center md:col-span-2">
            <h1 className="text-2xl font-semibold">This preview is not available</h1>
            <p className="text-text-secondary">The link may have been turned off by whoever shared it. Ask them for a new one.</p>
          </section>
        ) : (
          <>
            <section aria-labelledby="preview-heading" className="min-w-0 space-y-3">
              <h1 id="preview-heading" className="text-sm font-medium text-text-secondary">
                How this post will look on {networkName(shared.data.platform)}
              </h1>
              <div className="mx-auto max-w-xl">
                <PostPreview preview={shared.data} timeLabel={when(shared.data)?.replace(/^(Posted|Scheduled for) /, '')} />
              </div>
            </section>
            <aside className="space-y-4">
              <div className="space-y-1 rounded-lg border border-border-subtle bg-surface-raised p-4 text-sm">
                {when(shared.data) && <p className="font-medium">{when(shared.data)}</p>}
                {shared.data.external_post_url && (
                  <a href={shared.data.external_post_url} target="_blank" rel="noreferrer noopener" className="text-text-link hover:underline">
                    View the live post
                  </a>
                )}
                <p className="text-text-secondary">A preview shared from Olli Social. The network's own layout may differ slightly.</p>
              </div>
              <div className="space-y-3 rounded-lg border border-border-brand-subtle bg-fill-brand-subtle p-4">
                <p className="font-semibold">Plan, preview and publish posts like this one</p>
                <p className="text-sm text-text-secondary">Olli Social helps teams write, schedule and share posts across LinkedIn, X, Instagram and more.</p>
                <Button asChild className="w-full">
                  <Link to="/signup?ref=post_preview" onClick={tryOlli}>Try Olli Social</Link>
                </Button>
              </div>
            </aside>
          </>
        )}
      </main>
    </div>
  )
}
