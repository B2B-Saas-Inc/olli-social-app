import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { apiClient } from '@/api/client'
import { useWorkspace } from '@/hooks/useWorkspace'
import type {
  ExtensionToken,
  ExtensionSnapshot,
  PostAnalyticsSummary,
  EmployeeReachEntry,
  FollowerSnapshot,
  EnhancedLeaderboardEntry,
  CampaignMetrics,
  IncentiveReward,
  UserPointBalance,
  PointRedemption,
  CreateRewardInput,
  TrackedProfile,
  CreateTrackedProfileInput,
} from '@/types/analytics'

// ── Post Analytics ──

export function usePostAnalytics(dateRange?: string, { enabled = true }: { enabled?: boolean } = {}) {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: ['post-analytics', workspaceId, dateRange],
    queryFn: async () => {
      const response = await apiClient.get(`/workspaces/${workspaceId}/analytics/posts`, {
        params: dateRange ? { period: dateRange } : undefined,
      })
      return (response.data.data || response.data) as PostAnalyticsSummary
    },
    enabled: !!workspaceId && enabled,
  })
}

/** Each member's reach on their personal LinkedIn posts. Off with the analytics module. */
export function useEmployeeReach(dateRange?: string) {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: ['employee-reach', workspaceId, dateRange],
    queryFn: async () => {
      const response = await apiClient.get(`/workspaces/${workspaceId}/analytics/employees`, {
        params: dateRange ? { period: dateRange } : undefined,
      })
      return (response.data.data || response.data) as EmployeeReachEntry[]
    },
    enabled: !!workspaceId,
    retry: false,
  })
}

/** X bills every read, so X numbers are synced by hand, once a day. */
export function useSyncXMetrics() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: async () => {
      const response = await apiClient.post(`/workspaces/${workspaceId}/analytics/sync_x`)
      return response.data.data as { status: 'queued'; next_sync_at: string | null }
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['post-analytics', workspaceId] })
    },
  })
}

// ── Follower Growth ──

export function useFollowerGrowth() {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: ['follower-growth', workspaceId],
    queryFn: async () => {
      const response = await apiClient.get(`/workspaces/${workspaceId}/analytics/followers`)
      return (response.data.data || response.data) as FollowerSnapshot[]
    },
    enabled: !!workspaceId,
  })
}

// ── Extension Token ──

/** The API wraps the token in a resource; "no token" arrives as data: null. */
function toExtensionToken(resource: { attributes: ExtensionToken } | null): ExtensionToken | null {
  return resource ? resource.attributes : null
}

export function useExtensionToken() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()

  const [issued, setIssued] = useState<{ workspaceId: typeof workspaceId; value: string } | null>(null)

  const tokenQuery = useQuery({
    queryKey: ['extension-token', workspaceId],
    queryFn: async () => {
      const response = await apiClient.get(`/workspaces/${workspaceId}/extension_token`)
      return toExtensionToken(response.data.data)
    },
    enabled: !!workspaceId,
  })

  const generateMutation = useMutation({
    mutationFn: async () => {
      const response = await apiClient.post(`/workspaces/${workspaceId}/extension_token`)
      return toExtensionToken(response.data.data)
    },
    onSuccess: (created) => {
      setIssued(created?.token ? { workspaceId, value: created.token } : null)
      queryClient.invalidateQueries({ queryKey: ['extension-token', workspaceId] })
    },
  })

  const revokeMutation = useMutation({
    mutationFn: async () => {
      await apiClient.delete(`/workspaces/${workspaceId}/extension_token`)
    },
    onSuccess: () => {
      setIssued(null)
      queryClient.invalidateQueries({ queryKey: ['extension-token', workspaceId] })
    },
  })

  return {
    token: tokenQuery.data,
    // The API stores only a digest, so this is the one chance to copy it.
    issuedToken: issued?.workspaceId === workspaceId ? issued.value : null,
    isLoading: tokenQuery.isLoading,
    generate: generateMutation.mutate,
    isGenerating: generateMutation.isPending,
    revoke: revokeMutation.mutate,
    isRevoking: revokeMutation.isPending,
  }
}

// ── Extension Snapshots ──

export function useExtensionSnapshots(snapshotType?: string) {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: ['extension-snapshots', workspaceId, snapshotType],
    queryFn: async () => {
      const response = await apiClient.get(`/workspaces/${workspaceId}/extension_snapshots`, {
        params: snapshotType ? { snapshot_type: snapshotType } : undefined,
      })
      return (response.data.data || response.data) as ExtensionSnapshot[]
    },
    enabled: !!workspaceId,
  })
}

// ── Enhanced Leaderboard ──

export function useEnhancedLeaderboard(period?: string, teamId?: string) {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: ['leaderboard-enhanced', workspaceId, period, teamId],
    queryFn: async () => {
      const response = await apiClient.get(`/workspaces/${workspaceId}/leaderboard`, {
        params: {
          ...(period ? { period } : {}),
          ...(teamId ? { team_id: teamId } : {}),
          include_achievements: true,
          include_streaks: true,
        },
      })
      return (response.data.data || response.data) as EnhancedLeaderboardEntry[]
    },
    enabled: !!workspaceId,
  })
}

// ── Campaign Metrics ──

export function useCampaignMetrics(campaignId: string | undefined) {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: ['campaign-metrics', workspaceId, campaignId],
    queryFn: async () => {
      const response = await apiClient.get(
        `/workspaces/${workspaceId}/campaigns/${campaignId}/metrics`
      )
      return (response.data.data || response.data) as CampaignMetrics
    },
    enabled: !!workspaceId && !!campaignId,
  })
}

// ── Incentive Rewards ──

export function useIncentiveRewards() {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: ['incentive-rewards', workspaceId],
    queryFn: async () => {
      const response = await apiClient.get(`/workspaces/${workspaceId}/incentive_rewards`)
      return (response.data.data || response.data) as IncentiveReward[]
    },
    enabled: !!workspaceId,
  })
}

export function useCreateReward() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: async (data: CreateRewardInput) => {
      const response = await apiClient.post(`/workspaces/${workspaceId}/incentive_rewards`, {
        reward: data,
      })
      return response.data
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['incentive-rewards', workspaceId] })
    },
  })
}

// ── Point Balance ──

export function usePointBalance() {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: ['point-balance', workspaceId],
    queryFn: async () => {
      const response = await apiClient.get(`/workspaces/${workspaceId}/points/balance`)
      return (response.data.data || response.data) as UserPointBalance
    },
    enabled: !!workspaceId,
  })
}

// ── Point Redemptions ──

export function usePointRedemptions(scope?: 'mine' | 'all') {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: ['point-redemptions', workspaceId, scope],
    queryFn: async () => {
      const response = await apiClient.get(`/workspaces/${workspaceId}/point_redemptions`, {
        params: scope ? { scope } : undefined,
      })
      return (response.data.data || response.data) as PointRedemption[]
    },
    enabled: !!workspaceId,
  })
}

export function useRedeemReward() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: async (rewardId: string) => {
      const response = await apiClient.post(`/workspaces/${workspaceId}/point_redemptions`, {
        reward_id: rewardId,
      })
      return response.data
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['point-redemptions', workspaceId] })
      queryClient.invalidateQueries({ queryKey: ['point-balance', workspaceId] })
    },
  })
}

export function useUpdateRedemption() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: async ({
      redemptionId,
      action,
      notes,
    }: {
      redemptionId: string
      action: 'approve' | 'reject' | 'fulfill'
      notes?: string
    }) => {
      const response = await apiClient.patch(
        `/workspaces/${workspaceId}/point_redemptions/${redemptionId}/${action}`,
        { admin_notes: notes }
      )
      return response.data
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['point-redemptions', workspaceId] })
    },
  })
}

// ── Tracked Profiles ──

export function useTrackedProfiles(profileType?: 'vip' | 'influencer') {
  const { workspaceId } = useWorkspace()
  return useQuery({
    queryKey: ['tracked-profiles', workspaceId, profileType],
    queryFn: async () => {
      const response = await apiClient.get(`/workspaces/${workspaceId}/tracked_profiles`, {
        params: profileType ? { profile_type: profileType } : undefined,
      })
      return (response.data.data || response.data) as TrackedProfile[]
    },
    enabled: !!workspaceId,
  })
}

export function useCreateTrackedProfile() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: async (data: CreateTrackedProfileInput) => {
      const response = await apiClient.post(`/workspaces/${workspaceId}/tracked_profiles`, {
        tracked_profile: data,
      })
      return response.data
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['tracked-profiles', workspaceId] })
    },
  })
}

export function useDeleteTrackedProfile() {
  const { workspaceId } = useWorkspace()
  const queryClient = useQueryClient()
  return useMutation({
    mutationFn: async (profileId: string) => {
      await apiClient.delete(`/workspaces/${workspaceId}/tracked_profiles/${profileId}`)
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['tracked-profiles', workspaceId] })
    },
  })
}
