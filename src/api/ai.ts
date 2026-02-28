import { apiClient } from './client'

export interface GeneratePostInput {
  platform: string
  topic: string
  tone: string
  length: string
}

export interface GeneratePostResult {
  content: string
  tokens_used: number
}

export interface ImprovePostInput {
  content: string
  instruction: string
  platform: string
}

export interface ImprovePostResult {
  content: string
}

export interface VariationsInput {
  content: string
  count: number
  platform: string
}

export interface VariationsResult {
  variations: { content: string }[]
}

export interface HashtagsInput {
  content: string
  platform: string
}

export interface HashtagsResult {
  hashtags: string[]
}

export interface AnalyzeInput {
  content: string
  platform: string
}

export interface AnalyzeResult {
  score: number
  suggestions: string[]
  strengths: string[]
}

export interface AIUsageResult {
  current_month_tokens: number
  current_month_cost_cents: number
  monthly_token_limit: number
  by_feature: Record<string, number>
}

export interface CampaignGenerateInput {
  campaign_id: string
  snippet_body: string
  is_dm: boolean
  platform: string
  prompt?: string
}

export interface CampaignRecommendation {
  content: string
  platform: string
  explanation: string
  suggestedAssets: string[]
}

export interface CampaignGenerateResult {
  recommendations: CampaignRecommendation[]
  tokens_used: number
}

export const aiApi = {
  async generate(workspaceId: string, data: GeneratePostInput): Promise<GeneratePostResult> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/ai/generate`, data)
    return response.data
  },

  async improve(workspaceId: string, data: ImprovePostInput): Promise<ImprovePostResult> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/ai/improve`, data)
    return response.data
  },

  async variations(workspaceId: string, data: VariationsInput): Promise<VariationsResult> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/ai/variations`, data)
    return response.data
  },

  async hashtags(workspaceId: string, data: HashtagsInput): Promise<HashtagsResult> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/ai/hashtags`, data)
    return response.data
  },

  async analyze(workspaceId: string, data: AnalyzeInput): Promise<AnalyzeResult> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/ai/analyze`, data)
    return response.data
  },

  async getUsage(workspaceId: string): Promise<AIUsageResult> {
    const response = await apiClient.get(`/workspaces/${workspaceId}/ai/usage`)
    return response.data
  },

  async campaignGenerate(workspaceId: string, data: CampaignGenerateInput): Promise<CampaignGenerateResult> {
    const response = await apiClient.post(`/workspaces/${workspaceId}/ai/campaign_generate`, data)
    return response.data
  },
}
