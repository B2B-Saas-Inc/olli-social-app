import { useEffect, useMemo } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import { brandKitApi, type FontUpload } from '@/api/brandKit'
import { ensureFonts, type BrandFontContext } from '@/lib/studio/fonts'
import type { StudioBrandKit } from '@/lib/studio/types'
import { groupUploads, type FontSource, type UploadedFont } from '@/lib/brandFonts'

const key = (workspaceId: string) => ['brand-kit', workspaceId] as const

export function useBrandKit(workspaceId: string, enabled = true) {
  return useQuery({
    queryKey: key(workspaceId),
    queryFn: () => brandKitApi.get(workspaceId),
    enabled: !!workspaceId && enabled,
    staleTime: 1000 * 60 * 5,
  })
}

export function useUpdateBrandKit(workspaceId: string) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: (kit: Parameters<typeof brandKitApi.update>[1]) => brandKitApi.update(workspaceId, kit),
    onSuccess: (kit: StudioBrandKit) => {
      queryClient.setQueryData(key(workspaceId), kit)
      // Pages drawn in the brand follow the kit, so their previews are stale now.
      queryClient.invalidateQueries({ queryKey: ['bio-page', workspaceId] })
    },
  })
}

/** The Google Fonts catalog, for the font picker. Fetched once a session. */
export function useGoogleFonts(workspaceId: string, enabled = true) {
  return useQuery({
    queryKey: ['google-fonts', workspaceId],
    queryFn: () => brandKitApi.googleFonts(workspaceId),
    enabled: !!workspaceId && enabled,
    staleTime: Infinity,
    gcTime: Infinity,
  })
}

// The kit lists the uploads, so a change to them refetches the kit.
function useFontChange<T, R>(workspaceId: string, mutationFn: (input: T) => Promise<R>) {
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn,
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: key(workspaceId) })
      queryClient.invalidateQueries({ queryKey: ['bio-page', workspaceId] })
    },
  })
}

export function useUploadBrandFont(workspaceId: string) {
  return useFontChange(workspaceId, (upload: FontUpload) => brandKitApi.uploadFont(workspaceId, upload))
}

export function useDeleteBrandFont(workspaceId: string) {
  return useFontChange(workspaceId, (id: string) => brandKitApi.deleteFont(workspaceId, id))
}

/** What ensureFonts needs to load the kit's own fonts, once the kit has loaded. */
export function brandFontContext(kit: StudioBrandKit | undefined | null): BrandFontContext | undefined {
  if (!kit?.font_sources) return undefined
  return {
    sources: [kit.font_sources.heading, kit.font_sources.body],
    uploads: kit.uploaded_fonts ?? [],
    readFile: brandKitApi.fontFile,
  }
}

export function useBrandFontContext(kit: StudioBrandKit | undefined | null): BrandFontContext | undefined {
  return useMemo(() => brandFontContext(kit), [kit])
}

/**
 * Loads the brand kit's heading and body fonts into the page, for previews
 * drawn with HTML. The browser redraws text itself once a face arrives.
 */
export function useLoadBrandFonts(kit: StudioBrandKit | undefined | null) {
  const brand = useBrandFontContext(kit)
  useEffect(() => {
    if (!brand) return
    const families = [...new Set(brand.sources.map((source) => source.family))]
    ensureFonts(families, [400, 700], undefined, brand)
  }, [brand])
}

/** Loads every uploaded font, so the settings page can show each family in its own face. */
export function useLoadUploadedFonts(uploads: UploadedFont[] | undefined) {
  useEffect(() => {
    if (!uploads?.length) return
    const sources = groupUploads(uploads).map((f): FontSource => ({ family: f.family, source: 'upload', category: f.category }))
    ensureFonts(sources.map((f) => f.family), [400], undefined, { sources, uploads, readFile: brandKitApi.fontFile })
  }, [uploads])
}
