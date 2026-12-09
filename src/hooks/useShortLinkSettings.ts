import { useQuery } from '@tanstack/react-query'
import { shortLinksApi } from '@/api/shortLinks'
import { rememberShortLinkSettings, type ShortLinkSettings } from '@/lib/shortLinks'

/**
 * The workspace's short-link settings, also kept where Compose's length checks
 * read them. Call it where the post is held; it re-renders once they arrive.
 */
export function useShortLinkSettings(workspaceId: string | undefined): ShortLinkSettings | null {
  const query = useQuery({
    queryKey: ['short-link-settings', workspaceId],
    queryFn: async () => {
      const settings = await shortLinksApi.settings(workspaceId as string)
      rememberShortLinkSettings(settings)
      return settings
    },
    enabled: !!workspaceId,
    staleTime: 5 * 60 * 1000,
  })
  return query.data ?? null
}
