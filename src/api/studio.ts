import { apiClient, unwrapResource, unwrapResources } from './client'
import type { PaginationMeta } from '@/types'
import { imageName } from '@/lib/studio/encode'
import type {
  FillValues, Palette, StudioBrandKit, StudioDefinition, StudioFeedItem, StudioFonts, StudioRender, StudioTemplate,
} from '@/lib/studio/types'

const base = (workspaceId: string) => `/workspaces/${workspaceId}/studio`
const multipart = { headers: { 'Content-Type': 'multipart/form-data' } }

export interface TemplateChanges {
  name?: string
  use_brand_kit?: boolean
  definition?: StudioDefinition
  thumbnail?: Blob
}

export interface SaveRenderInput {
  /** One JPEG (or PNG) per size: the template's own size first, then the other standard shapes. Saved as one Library stack. */
  files: Blob[]
  values: FillValues
  caption: string
  compose: boolean
  /** The RSS item the image was filled from; its link goes in the Compose draft. */
  feedItemId?: string | null
}

export const studioApi = {
  async list(workspaceId: string, page = 1): Promise<{ templates: StudioTemplate[]; meta?: PaginationMeta }> {
    const response = await apiClient.get(`${base(workspaceId)}/templates`, { params: { page, per_page: 48 } })
    return { templates: unwrapResources(response.data.data), meta: response.data.meta }
  },

  async get(workspaceId: string, id: string): Promise<StudioTemplate> {
    const response = await apiClient.get(`${base(workspaceId)}/templates/${id}`)
    return unwrapResource(response.data.data)
  },

  /** Uploads a screenshot; the template comes back "extracting" while AI reads it. */
  async create(workspaceId: string, file: File, onProgress?: (fraction: number) => void): Promise<StudioTemplate> {
    const form = new FormData()
    form.append('source_image', file)
    const response = await apiClient.post(`${base(workspaceId)}/templates`, form, {
      ...multipart,
      onUploadProgress: (event) => onProgress?.(event.progress ?? 0),
    })
    return unwrapResource(response.data.data)
  },

  async update(workspaceId: string, id: string, changes: TemplateChanges): Promise<StudioTemplate> {
    const form = new FormData()
    if (changes.name !== undefined) form.append('name', changes.name)
    if (changes.use_brand_kit !== undefined) form.append('use_brand_kit', String(changes.use_brand_kit))
    if (changes.definition) form.append('definition', JSON.stringify(changes.definition))
    if (changes.thumbnail) form.append('thumbnail', changes.thumbnail, 'thumbnail.png')
    const response = await apiClient.patch(`${base(workspaceId)}/templates/${id}`, form, multipart)
    return unwrapResource(response.data.data)
  },

  async destroy(workspaceId: string, id: string): Promise<void> {
    await apiClient.delete(`${base(workspaceId)}/templates/${id}`)
  },

  async duplicate(workspaceId: string, id: string): Promise<StudioTemplate> {
    const response = await apiClient.post(`${base(workspaceId)}/templates/${id}/duplicate`)
    return unwrapResource(response.data.data)
  },

  async retry(workspaceId: string, id: string): Promise<StudioTemplate> {
    const response = await apiClient.post(`${base(workspaceId)}/templates/${id}/retry`)
    return unwrapResource(response.data.data)
  },

  async suggestCopy(workspaceId: string, id: string, topic: string): Promise<Record<string, string>> {
    const response = await apiClient.post(`${base(workspaceId)}/templates/${id}/suggest_copy`, { topic })
    return response.data.data.values
  },

  /** The screenshot's bytes, served by the API so the canvas stays readable. */
  async sourceImage(workspaceId: string, id: string): Promise<Blob> {
    const response = await apiClient.get(`${base(workspaceId)}/templates/${id}/source`, { responseType: 'blob' })
    return response.data
  },

  /** A Library image's bytes, for drawing into a template. */
  async libraryImage(workspaceId: string, assetId: string): Promise<Blob> {
    const response = await apiClient.get(`${base(workspaceId)}/images/${assetId}`, { responseType: 'blob' })
    return response.data
  },

  /** RSS items, newest first, as a template's {{tokens}} read them. */
  async feedItems(workspaceId: string, feedId?: string | null): Promise<StudioFeedItem[]> {
    const response = await apiClient.get(`${base(workspaceId)}/feed_items`, {
      params: { per_page: 20, ...(feedId && { feed_id: feedId }) },
    })
    return unwrapResources(response.data.data)
  },

  /** An RSS item's picture, fetched by the API from the feed's server so the canvas stays exportable. */
  async feedImage(workspaceId: string, itemId: string): Promise<Blob> {
    const response = await apiClient.get(`${base(workspaceId)}/feed_items/${itemId}/image`, { responseType: 'blob' })
    return response.data
  },

  async renders(workspaceId: string, templateId: string): Promise<StudioRender[]> {
    const response = await apiClient.get(`${base(workspaceId)}/templates/${templateId}/renders`, { params: { per_page: 12 } })
    return unwrapResources(response.data.data)
  },

  async saveRender(
    workspaceId: string, templateId: string, input: SaveRenderInput,
  ): Promise<{ render: StudioRender; draftId: string | null }> {
    const form = new FormData()
    input.files.forEach((file, index) => form.append('files[]', file, imageName(`studio-${index + 1}`, file.type)))
    form.append('values', JSON.stringify(input.values))
    form.append('caption', input.caption)
    form.append('compose', String(input.compose))
    if (input.feedItemId) form.append('feed_item_id', input.feedItemId)
    const response = await apiClient.post(`${base(workspaceId)}/templates/${templateId}/renders`, form, multipart)
    return { render: unwrapResource(response.data.data), draftId: response.data.meta?.draft_id ?? null }
  },

  async brandKit(workspaceId: string): Promise<StudioBrandKit> {
    const response = await apiClient.get(`${base(workspaceId)}/brand_kit`)
    return response.data.data
  },

  async updateBrandKit(
    workspaceId: string, kit: { palette?: Partial<Palette>; fonts?: Partial<StudioFonts>; logo_asset_id?: string | null },
  ): Promise<StudioBrandKit> {
    const response = await apiClient.patch(`${base(workspaceId)}/brand_kit`, { brand_kit: kit })
    return response.data.data
  },
}
