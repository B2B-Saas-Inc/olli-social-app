import { useEffect, useState } from 'react'
import { useQueries } from '@tanstack/react-query'
import { shortLinksApi, type PreviewLinkInput } from '@/api/shortLinks'
import { linkPlan, type LinkChoice, type ShortLinkSettings } from '@/lib/shortLinks'

/** Waits for typing to stop, so a half-written address doesn't get a link. */
const SETTLE_MS = 1000

function useSettled(value: string): string {
  const [settled, setSettled] = useState(value)
  useEffect(() => {
    const timer = setTimeout(() => setSettled(value), SETTLE_MS)
    return () => clearTimeout(timer)
  }, [value])
  return settled
}

/**
 * The short links one network's version of a post will use, by the address each
 * one shortens. An address is missing until its link is made.
 */
export function useShortLinks(
  workspaceId: string,
  settings: ShortLinkSettings | null | undefined,
  urls: string[],
  post: Omit<PreviewLinkInput, 'url' | 'link_settings'>,
  links?: LinkChoice,
): Record<string, string> {
  const plan = linkPlan(settings, links)
  // Which links stay long doesn't change what a short one is, so only UTM values are sent.
  const link_settings: LinkChoice = { skip: [], shorten: true, utm: links?.utm }
  const wanted = JSON.stringify([...new Set(urls)].filter((url) => !plan.reason(url)).map((url) => ({ ...post, url, link_settings })))
  const inputs = JSON.parse(useSettled(wanted)) as PreviewLinkInput[]
  const results = useQueries({
    queries: inputs.map((input) => ({
      queryKey: ['short-link', workspaceId, input],
      queryFn: () => shortLinksApi.previewLink(workspaceId, input),
      enabled: !!workspaceId,
      retry: false,
      staleTime: 60_000,
    })),
  })

  return Object.fromEntries(inputs.flatMap((input, index) => {
    const made = results[index]?.data
    return made ? [[input.url, made.short_url]] : []
  }))
}
