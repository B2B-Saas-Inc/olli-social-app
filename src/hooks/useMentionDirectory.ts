import { useQuery } from '@tanstack/react-query'
import { mentionsApi } from '@/api/mentions'
import { knownMention, mentionIds, rememberMentions } from '@/lib/mentions'

/**
 * Loads the profiles that the tags in these texts name, so that names, handles
 * and length checks are right for each network. Call it where the texts are
 * held; it re-renders once they arrive.
 */
export function useMentionDirectory(workspaceId: string | undefined, texts: string[]): void {
  const missing = mentionIds(...texts).filter((id) => !knownMention(id)).sort()
  useQuery({
    queryKey: ['mention-profiles', workspaceId, missing.join(',')],
    queryFn: async () => {
      const profiles = await mentionsApi.lookup(workspaceId as string, missing)
      rememberMentions(profiles)
      return profiles
    },
    enabled: !!workspaceId && missing.length > 0,
    staleTime: Infinity,
  })
}
