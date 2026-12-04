import { useEffect } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { workspacesApi } from '@/api/workspaces'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Button } from '@/components/ui/button'

// A link from outside the app (?workspace=<id>) switches to that workspace before
// anything loads, so the page it names is not looked up in whichever workspace
// this browser last used. The API decides whether the person may open it.
export function LinkedWorkspace({ children }: { children: React.ReactNode }) {
  const [searchParams, setSearchParams] = useSearchParams()
  const linkedId = searchParams.get('workspace')
  const setCurrentWorkspace = useWorkspaceStore((s) => s.setCurrentWorkspace)
  const query = useQuery({
    queryKey: ['linked-workspace', linkedId],
    queryFn: () => workspacesApi.get(linkedId!),
    enabled: !!linkedId,
    retry: false,
    gcTime: 0,
  })

  useEffect(() => {
    if (!linkedId || !query.data) return
    setCurrentWorkspace(query.data)
    setSearchParams(
      (params) => {
        const rest = new URLSearchParams(params)
        rest.delete('workspace')
        return rest
      },
      { replace: true }
    )
  }, [linkedId, query.data, setCurrentWorkspace, setSearchParams])

  if (!linkedId) return <>{children}</>
  if (!query.isError) return <LoadingSpinner />

  return (
    <div className="flex min-h-screen items-center justify-center bg-background px-4">
      <div className="max-w-md space-y-4 text-center">
        <h1 className="text-xl font-semibold">This link couldn&apos;t be opened</h1>
        <p role="alert" className="text-sm text-muted-foreground">
          We couldn&apos;t load the workspace it points to. Check that you&apos;re signed in with an
          account that belongs to that workspace.
        </p>
        <div className="flex justify-center gap-2">
          <Button onClick={() => query.refetch()}>Try again</Button>
          <Button variant="outline" asChild>
            <Link to="/">Go to dashboard</Link>
          </Button>
        </div>
      </div>
    </div>
  )
}
