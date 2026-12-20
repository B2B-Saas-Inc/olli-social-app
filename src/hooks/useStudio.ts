import { useMutation, useQueries, useQuery, useQueryClient } from '@tanstack/react-query'
import { assetsApi } from '@/api/assets'
import { rssFeedsApi } from '@/api/rssFeeds'
import { studioApi } from '@/api/studio'
import type { SaveRenderInput, TemplateChanges } from '@/api/studio'
import { decodeImage } from '@/lib/studio/canvas'
import { feedItemIdOf } from '@/lib/studio/fill'
import type { LoadedImage } from '@/lib/studio/draw'
import type { StudioTemplate } from '@/lib/studio/types'
import type { StackSize } from '@/lib/studio/sizes'
import type { Asset } from '@/types'

const keys = {
  templates: (workspaceId: string) => ['studio-templates', workspaceId] as const,
  template: (workspaceId: string, id: string) => ['studio-template', workspaceId, id] as const,
  renders: (workspaceId: string, id: string) => ['studio-renders', workspaceId, id] as const,
  image: (workspaceId: string, id: string) => ['studio-image', workspaceId, id] as const,
  source: (workspaceId: string, id: string) => ['studio-source', workspaceId, id] as const,
  feedItems: (workspaceId: string, feedId: string | null) => ['studio-feed-items', workspaceId, feedId] as const,
  figma: (workspaceId: string) => ['studio-figma', workspaceId] as const,
}

const POLL_MS = 3000

/** The workspace's templates; polls while any of them is still being made. */
export function useStudioTemplates(workspaceId: string, enabled = true) {
  return useQuery({
    queryKey: keys.templates(workspaceId),
    queryFn: () => studioApi.list(workspaceId),
    enabled: !!workspaceId && enabled,
    refetchInterval: (query) =>
      query.state.data?.templates.some((t) => t.status === 'extracting') ? POLL_MS : false,
  })
}

export function useStudioTemplate(workspaceId: string, id: string) {
  return useQuery({
    queryKey: keys.template(workspaceId, id),
    queryFn: () => studioApi.get(workspaceId, id),
    enabled: !!workspaceId && !!id,
    refetchInterval: (query) => (query.state.data?.status === 'extracting' ? POLL_MS : false),
  })
}

export function useStudioRenders(workspaceId: string, id: string, enabled: boolean) {
  return useQuery({
    queryKey: keys.renders(workspaceId, id),
    queryFn: () => studioApi.renders(workspaceId, id),
    enabled: !!workspaceId && !!id && enabled,
  })
}

type IdentifiedImage = LoadedImage & { id: string }
type ImageResult = { data?: IdentifiedImage; isLoading: boolean; isError: boolean }

// Module level, so TanStack keeps the combined value while no image changes
// and drawing does not repeat on every render.
function combineImages(results: ImageResult[]) {
  const images = new Map<string, LoadedImage>()
  for (const result of results) if (result.data) images.set(result.data.id, result.data)
  return {
    images,
    loading: results.some((r) => r.isLoading),
    failed: results.filter((r) => r.isError).length,
  }
}

/**
 * Decoded images by image key (a Library asset id, or "feed:<item id>" for an
 * RSS item's picture), all fetched through the API so the canvas can export.
 */
export function useStudioImages(workspaceId: string, imageKeys: string[]) {
  return useQueries({
    queries: imageKeys.map((id) => ({
      queryKey: keys.image(workspaceId, id),
      queryFn: async (): Promise<IdentifiedImage> => {
        const feedItemId = feedItemIdOf(id)
        const blob = feedItemId
          ? await studioApi.feedImage(workspaceId, feedItemId)
          : await studioApi.libraryImage(workspaceId, id)
        return { id, ...(await decodeImage(blob)) }
      },
      enabled: !!workspaceId,
      staleTime: Infinity,
      gcTime: 1000 * 60 * 10,
      retry: 1,
    })),
    combine: combineImages,
  })
}

/** The screenshot a template was read from, decoded for drawing behind the editor. */
export function useStudioSource(workspaceId: string, template: StudioTemplate | undefined) {
  return useQuery({
    queryKey: keys.source(workspaceId, template?.id ?? ''),
    queryFn: async () => decodeImage(await studioApi.sourceImage(workspaceId, template!.id)),
    enabled: !!workspaceId && !!template?.source_image_url,
    staleTime: Infinity,
  })
}

export function useCreateStudioTemplate(workspaceId: string) {
  const queryClient = useQueryClient()
  return useMutation({
    // A Library image is sent as a new upload: the template keeps its own copy.
    mutationFn: async (input: { file: File; onProgress?: (fraction: number) => void } | { asset: Asset }) => {
      if ('file' in input) return studioApi.create(workspaceId, input.file, input.onProgress)
      const blob = await studioApi.libraryImage(workspaceId, input.asset.id)
      const file = new File([blob], input.asset.name || 'library-image', { type: blob.type || 'image/png' })
      return studioApi.create(workspaceId, file)
    },
    onSuccess: () => queryClient.invalidateQueries({ queryKey: keys.templates(workspaceId) }),
  })
}

function useTemplateMutation<TInput>(
  workspaceId: string,
  mutationFn: (input: TInput) => Promise<StudioTemplate>,
) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn,
    onSuccess: (template) => {
      queryClient.setQueryData(keys.template(workspaceId, template.id), template)
      queryClient.invalidateQueries({ queryKey: keys.templates(workspaceId) })
    },
  })
}

/** Olli designs a template from a description. One AI request is counted. */
export function useGenerateStudioTemplate(workspaceId: string) {
  const queryClient = useQueryClient()
  const mutation = useTemplateMutation(workspaceId, (input: { prompt: string; size: StackSize['key'] }) =>
    studioApi.generate(workspaceId, input))
  return {
    ...mutation,
    mutate: (input: Parameters<typeof mutation.mutate>[0], options?: Parameters<typeof mutation.mutate>[1]) =>
      mutation.mutate(input, {
        ...options,
        onSettled: (...args) => {
          queryClient.invalidateQueries({ queryKey: ['plan-features'] })
          options?.onSettled?.(...args)
        },
      }),
  }
}

export function useBlankStudioTemplate(workspaceId: string) {
  return useTemplateMutation(workspaceId, (input: { size: StackSize['key']; name?: string }) =>
    studioApi.blank(workspaceId, input))
}

export function useImportFigmaTemplate(workspaceId: string) {
  return useTemplateMutation(workspaceId, (url: string) => studioApi.importFigma(workspaceId, url))
}

/** The signed-in person's Figma connection. */
export function useFigmaConnection(workspaceId: string, enabled: boolean) {
  return useQuery({
    queryKey: keys.figma(workspaceId),
    queryFn: () => studioApi.figmaConnection(workspaceId),
    enabled: !!workspaceId && enabled,
  })
}

export function useDisconnectFigma(workspaceId: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: () => studioApi.disconnectFigma(workspaceId),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: keys.figma(workspaceId) }),
  })
}

export function useUpdateStudioTemplate(workspaceId: string, id: string) {
  return useTemplateMutation(workspaceId, (changes: TemplateChanges) => studioApi.update(workspaceId, id, changes))
}

export function useRetryStudioTemplate(workspaceId: string) {
  return useTemplateMutation(workspaceId, (id: string) => studioApi.retry(workspaceId, id))
}

export function useDuplicateStudioTemplate(workspaceId: string) {
  return useTemplateMutation(workspaceId, (id: string) => studioApi.duplicate(workspaceId, id))
}

export function useDeleteStudioTemplate(workspaceId: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: (id: string) => studioApi.destroy(workspaceId, id),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: keys.templates(workspaceId) }),
  })
}

export function useSuggestStudioCopy(workspaceId: string, id: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: (topic: string) => studioApi.suggestCopy(workspaceId, id, topic),
    // One AI request was counted.
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['plan-features'] }),
  })
}

export function useSaveStudioRender(workspaceId: string, id: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: (input: SaveRenderInput) => studioApi.saveRender(workspaceId, id, input),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: keys.renders(workspaceId, id) })
      queryClient.invalidateQueries({ queryKey: keys.templates(workspaceId) })
      queryClient.invalidateQueries({ queryKey: ['assets', workspaceId] })
    },
  })
}

/** The workspace's RSS feeds, for choosing where to fill a template from. */
export function useStudioFeeds(workspaceId: string, enabled: boolean) {
  return useQuery({
    queryKey: ['rss-feeds', workspaceId],
    queryFn: () => rssFeedsApi.list(workspaceId),
    enabled: !!workspaceId && enabled,
    staleTime: 1000 * 60,
  })
}

/** Recent RSS items, newest first, from one feed or all of them. */
export function useStudioFeedItems(workspaceId: string, feedId: string | null, enabled: boolean) {
  return useQuery({
    queryKey: keys.feedItems(workspaceId, feedId),
    queryFn: () => studioApi.feedItems(workspaceId, feedId),
    enabled: !!workspaceId && enabled,
    staleTime: 1000 * 30,
  })
}

/** Images in the Library, for picking into a template. */
export function useLibraryImages(workspaceId: string, search: string, enabled: boolean) {
  const filters = { asset_type: 'image', per_page: 48, ...(search && { search }) }
  return useQuery({
    queryKey: ['assets', workspaceId, filters],
    queryFn: () => assetsApi.list(workspaceId, filters),
    enabled: !!workspaceId && enabled,
  })
}

/** One Library asset's details, for showing its thumbnail. */
export function useLibraryAsset(workspaceId: string, assetId: string | null | undefined) {
  return useQuery({
    queryKey: ['asset', workspaceId, assetId],
    queryFn: () => assetsApi.get(workspaceId, assetId!),
    enabled: !!workspaceId && !!assetId,
    staleTime: 1000 * 60 * 5,
  })
}
