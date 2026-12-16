import { useMutation } from '@tanstack/react-query'
import { Loader2 } from 'lucide-react'
import toast from 'react-hot-toast'
import { shortLinksApi, type TestLinkInput } from '@/api/shortLinks'
import { Button } from '@/components/ui/button'
import { PLATFORM_NAMES } from '@/lib/social'
import { apiErrorMessage } from '@/utils/apiError'

/**
 * Makes a real short link for one destination, to open before the post is sent.
 * Give it a key from its input, so a changed post asks for a new one.
 */
export function TestLink({ workspaceId, input }: { workspaceId: string; input: TestLinkInput }) {
  const make = useMutation({
    mutationFn: () => shortLinksApi.testLink(workspaceId, input),
    onError: (error) => toast.error(apiErrorMessage(error, 'The test link was not made.')),
  })

  if (make.data) {
    return (
      <span className="block">
        <a href={make.data.short_url} target="_blank" rel="noreferrer" className="break-all font-mono text-text-link underline">
          {make.data.short_url}
        </a>
        <span className="block text-muted-foreground">A test link for {PLATFORM_NAMES[input.platform]}. The post gets its own when it is sent.</span>
      </span>
    )
  }

  return (
    <Button type="button" variant="outline" size="sm" className="mt-1 h-7 text-xs" disabled={make.isPending} onClick={() => make.mutate()}>
      {make.isPending && <Loader2 className="mr-1 h-3 w-3 animate-spin" aria-hidden="true" />}
      Make a test link
    </Button>
  )
}
