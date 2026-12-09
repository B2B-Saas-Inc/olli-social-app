import { apiClient } from './client'
import type { Palette, StudioBrandKit, StudioFonts } from '@/lib/studio/types'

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
}
