import { apiClient } from './client'
import type { GoogleFont, UploadedFont } from '@/lib/brandFonts'
import type { Palette, StudioBrandKit, StudioFonts } from '@/lib/studio/types'

// A FormData body; the browser sets the multipart boundary itself.
const multipart = { headers: { 'Content-Type': 'multipart/form-data' } }

export interface FontUpload {
  file: File
  family: string
  weight: number
  style: 'normal' | 'italic'
  category: string
}

/** The company's colours, fonts and logo. Studio templates and Link in bio pages draw from it. */
export const brandKitApi = {
  async get(workspaceId: string): Promise<StudioBrandKit> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/brand_kit`)
    return response.data.data
  },

  async update(
    workspaceId: string, kit: { palette?: Partial<Palette>; fonts?: Partial<StudioFonts>; logo_asset_id?: string | null },
  ): Promise<StudioBrandKit> {
    const response = await apiClient.patch(`/workspaces/${workspaceId}/brand_kit`, { brand_kit: kit })
    return response.data.data
  },

  /** Every family on Google Fonts, most popular first. */
  async googleFonts(workspaceId: string): Promise<GoogleFont[]> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/brand_kit/google_fonts`)
    return response.data.data
  },

  async uploadFont(workspaceId: string, upload: FontUpload): Promise<UploadedFont> {
    const form = new FormData()
    form.append('file', upload.file)
    form.append('family', upload.family)
    form.append('weight', String(upload.weight))
    form.append('style', upload.style)
    form.append('category', upload.category)
    const response = await apiClient.post(`/workspaces/${workspaceId}/brand_kit/fonts`, form, multipart)
    return response.data.data
  },

  async deleteFont(workspaceId: string, id: string): Promise<void> {
    await apiClient.delete(`/workspaces/${workspaceId}/brand_kit/fonts/${id}`)
  },

  /** An uploaded font's bytes, for the FontFace API. */
  async fontFile(font: UploadedFont): Promise<ArrayBuffer> {
    const response = await apiClient.get(font.file_path, { responseType: 'arraybuffer' })
    return response.data
  },
}
