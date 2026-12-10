import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import {
  Trophy, ArrowUp, ArrowDown, Minus, Medal, Star, Flame,
} from 'lucide-react'
import {
  BarChart, Bar, XAxis, YAxis, CartesianGrid, Tooltip as RechartsTooltip,
  ResponsiveContainer, Legend,
} from 'recharts'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useAuthStore } from '@/stores/authStore'
import { leaderboardApi, type LeaderboardEntry } from '@/api/leaderboard'
import { teamsApi } from '@/api/teams'
import { PageHeader } from '@/components/shared/PageHeader'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { EmptyState } from '@/components/shared/EmptyState'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Badge } from '@/components/ui/badge'
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from '@/components/ui/select'
import { Tabs, TabsList, TabsTrigger } from '@/components/ui/tabs'
import {
  Tooltip, TooltipContent, TooltipProvider, TooltipTrigger,
} from '@/components/ui/tooltip'
import { cn, getInitials, formatNumber } from '@/lib/utils'
import type { UserStreak, UserAchievement, AchievementType } from '@/types/analytics'

// Period quick tabs
const PERIOD_TABS = [
  { value: 'current_week', label: 'This Week' },
  { value: 'current_month', label: 'This Month' },
  { value: 'all_time', label: 'All Time' },
]

const ACHIEVEMENT_CONFIG: Record<AchievementType, { label: string; color: string }> = {
  first_post: { label: 'First Post', color: 'bg-blue-100 text-blue-700' },
  ten_post_club: { label: '10 Posts', color: 'bg-green-100 text-green-700' },
  fifty_post_club: { label: '50 Posts', color: 'bg-emerald-100 text-emerald-700' },
  campaign_champion: { label: 'Campaign Champ', color: 'bg-purple-100 text-purple-700' },
  impressions_10k: { label: '10K Impressions', color: 'bg-orange-100 text-orange-700' },
  impressions_50k: { label: '50K Impressions', color: 'bg-amber-100 text-amber-700' },
  impressions_100k: { label: '100K Impressions', color: 'bg-red-100 text-red-700' },
  top_performer: { label: 'Top Performer', color: 'bg-yellow-100 text-yellow-700' },
  streak_champion: { label: 'Streak Champ', color: 'bg-pink-100 text-pink-700' },
}

function RankBadge({ rank }: { rank: number }) {
  if (rank === 1) {
    return (
      <div className="flex h-9 w-9 items-center justify-center rounded-full bg-yellow-100 text-yellow-600">
        <Trophy className="h-5 w-5" />
      </div>
    )
  }
  if (rank === 2) {
    return (
      <div className="flex h-9 w-9 items-center justify-center rounded-full bg-gray-100 text-gray-500">
        <Medal className="h-5 w-5" />
      </div>
    )
  }
  if (rank === 3) {
    return (
      <div className="flex h-9 w-9 items-center justify-center rounded-full bg-orange-100 text-orange-500">
        <Star className="h-5 w-5" />
      </div>
    )
  }
  return (
    <div className="flex h-9 w-9 items-center justify-center rounded-full bg-muted text-muted-foreground font-bold text-sm">
      {rank}
    </div>
  )
}

function RankMovementIndicator({ current, previous }: { current: number; previous?: number | null }) {
  if (previous == null || previous === current) {
    return null
  }
  const delta = previous - current // positive means moved up
  if (delta > 0) {
    return (
      <span className="flex items-center gap-0.5 text-xs font-medium text-green-600">
        <ArrowUp className="h-3 w-3" />
        {delta}
      </span>
    )
  }
  return (
    <span className="flex items-center gap-0.5 text-xs font-medium text-red-600">
      <ArrowDown className="h-3 w-3" />
      {Math.abs(delta)}
    </span>
  )
}

function TrendIndicator({ trend, delta }: { trend?: 'up' | 'down' | 'same'; delta?: number }) {
  if (!trend || trend === 'same') {
    return (
      <span className="flex items-center gap-0.5 text-xs text-muted-foreground">
        <Minus className="h-3 w-3" />
        <span>--</span>
      </span>
    )
  }
  if (trend === 'up') {
    return (
      <span className="flex items-center gap-0.5 text-xs text-green-600">
        <ArrowUp className="h-3 w-3" />
        <span>{delta ?? 0}</span>
      </span>
    )
  }
  return (
    <span className="flex items-center gap-0.5 text-xs text-red-600">
      <ArrowDown className="h-3 w-3" />
      <span>{delta ?? 0}</span>
    </span>
  )
}

function StreakBadge({ streak }: { streak?: UserStreak }) {
  if (!streak || streak.current_streak < 1) return null
  return (
    <TooltipProvider>
      <Tooltip>
        <TooltipTrigger asChild>
          <span className="inline-flex items-center gap-0.5 text-xs font-medium text-orange-600">
            <Flame className="h-3.5 w-3.5" />
            {streak.current_streak}
          </span>
        </TooltipTrigger>
        <TooltipContent>
          <p className="text-xs">{streak.current_streak} day streak (best: {streak.longest_streak})</p>
        </TooltipContent>
      </Tooltip>
    </TooltipProvider>
  )
}

function AchievementBadges({ achievements }: { achievements?: UserAchievement[] }) {
  if (!achievements || achievements.length === 0) return null
  return (
    <div className="flex flex-wrap gap-1 mt-1">
      {achievements.map((achievement) => {
        const config = ACHIEVEMENT_CONFIG[achievement.achievement_type as AchievementType]
        if (!config) return null
        return (
          <Badge
            key={achievement.achievement_type}
            variant="secondary"
            className={cn('text-[10px] px-1.5 py-0', config.color)}
          >
            {config.label}
          </Badge>
        )
      })}
    </div>
  )
}

function EngagementTooltipContent({ breakdown }: { breakdown: LeaderboardEntry['engagement_breakdown'] }) {
  if (!breakdown) return null

  const items = [
    { label: 'Drafts', value: breakdown.drafts, rate: 'x1pt' },
    { label: 'Published', value: breakdown.published, rate: 'x3pt' },
    // Verified: like 1, comment 2, repost 3. Self-reported shares: 1 per post.
    { label: 'Verified amplifications', value: breakdown.verified_amplifications ?? 0, rate: 'x1–3pt' },
    { label: 'Self-reported shares', value: breakdown.self_reported_amplifications ?? 0, rate: 'x1pt' },
    { label: 'LinkedIn Likes', value: breakdown.linkedin_likes, rate: 'x1pt' },
    { label: 'LinkedIn Comments', value: breakdown.linkedin_comments, rate: 'x2pt' },
    { label: 'LinkedIn Shares', value: breakdown.linkedin_shares, rate: 'x3pt' },
    {
      label: 'LinkedIn Impressions',
      value: breakdown.linkedin_impressions ?? 0,
      rate: `(1pt per ${breakdown.impressions_per_point ?? 100})`,
    },
  ]

  return (
    <div className="space-y-1 text-xs">
      <p className="font-semibold mb-1">Score Breakdown</p>
      {items.map((item) => (
        <div key={item.label} className="flex justify-between gap-4">
          <span>{item.label} {item.rate}</span>
          <span className="font-medium">{formatNumber(item.value)}</span>
        </div>
      ))}
    </div>
  )
}

function formatEmv(usd: number): string {
  if (usd >= 1000) return `$${(usd / 1000).toFixed(1)}K`
  return `$${usd.toFixed(0)}`
}

function MyStatsCard({ entry }: { entry: (LeaderboardEntry & { streak?: UserStreak; achievements?: UserAchievement[]; emv_usd?: number; previous_rank?: number | null }) | undefined }) {
  if (!entry) return null

  const trendText = entry.trend === 'up'
    ? `Up ${entry.trend_delta} spots from last period`
    : entry.trend === 'down'
    ? `Down ${entry.trend_delta} spots from last period`
    : 'No change from last period'

  const trendColor = entry.trend === 'up'
    ? 'text-green-600'
    : entry.trend === 'down'
    ? 'text-red-600'
    : 'text-muted-foreground'

  return (
    <Card className="border-primary/30 bg-primary/5">
      <CardContent className="p-5">
        <div className="flex items-center justify-between">
          <div className="flex items-center gap-4">
            <RankBadge rank={entry.rank} />
            <div>
              <div className="flex items-center gap-2">
                <p className="text-sm text-muted-foreground">Your Rank</p>
                <RankMovementIndicator current={entry.rank} previous={entry.previous_rank} />
                <StreakBadge streak={entry.streak} />
              </div>
              <p className="text-3xl font-bold">#{entry.rank}</p>
            </div>
          </div>
          <div className="text-right">
            <p className="text-sm text-muted-foreground">Score</p>
            <p className="text-3xl font-bold text-primary">{formatNumber(entry.score)}</p>
            <p className={cn('text-xs mt-1', trendColor)}>{trendText}</p>
          </div>
          <div className="hidden sm:flex gap-4 text-center">
            <div>
              <p className="text-xl font-semibold">{entry.drafts_count}</p>
              <p className="text-xs text-muted-foreground">Drafts</p>
            </div>
            <div>
              <p className="text-xl font-semibold">{entry.published_count}</p>
              <p className="text-xs text-muted-foreground">Published</p>
            </div>
            <div>
              <p className="text-xl font-semibold">{entry.amplifications_count}</p>
              <p className="text-xs text-muted-foreground">Amplifications</p>
            </div>
            {entry.emv_usd != null && (
              <div>
                <p className="text-xl font-semibold">{formatEmv(entry.emv_usd)}</p>
                <p className="text-xs text-muted-foreground">EMV</p>
              </div>
            )}
          </div>
        </div>
        <AchievementBadges achievements={entry.achievements} />
      </CardContent>
    </Card>
  )
}

function RankingRow({
  entry,
  isCurrentUser,
}: {
  entry: LeaderboardEntry & { streak?: UserStreak; achievements?: UserAchievement[]; emv_usd?: number; previous_rank?: number | null }
  isCurrentUser: boolean
}) {
  return (
    <TooltipProvider>
      <div
        className={cn(
          'flex items-center gap-4 rounded-lg border p-3 transition-colors',
          isCurrentUser && 'border-primary bg-primary/5'
        )}
      >
        <div className="flex items-center gap-1">
          <RankBadge rank={entry.rank} />
          <RankMovementIndicator current={entry.rank} previous={entry.previous_rank} />
        </div>

        <Avatar className="h-10 w-10">
          <AvatarImage src={entry.user.photo_url || undefined} />
          <AvatarFallback>
            {getInitials(entry.user.display_name || entry.user.email)}
          </AvatarFallback>
        </Avatar>

        <div className="flex-1 min-w-0">
          <div className="flex items-center gap-2">
            <p className="text-sm font-medium truncate">
              {entry.user.display_name || entry.user.email}
            </p>
            {isCurrentUser && (
              <Badge variant="secondary" className="text-[10px] px-1.5 py-0">
                You
              </Badge>
            )}
            <StreakBadge streak={entry.streak} />
          </div>
          <AchievementBadges achievements={entry.achievements} />
        </div>

        {/* Reach on personal LinkedIn posts */}
        {(entry.engagement_breakdown?.linkedin_impressions ?? 0) > 0 && (
          <div className="text-right hidden sm:block">
            <p className="text-sm font-medium">{formatNumber(entry.engagement_breakdown.linkedin_impressions ?? 0)}</p>
            <p className="text-[10px] text-muted-foreground">Impressions</p>
          </div>
        )}

        {/* EMV column */}
        {entry.emv_usd != null && (
          <div className="text-right hidden sm:block">
            <p className="text-sm font-medium text-emerald-600">{formatEmv(entry.emv_usd)}</p>
            <p className="text-[10px] text-muted-foreground">EMV</p>
          </div>
        )}

        <TrendIndicator trend={entry.trend} delta={entry.trend_delta} />

        <Tooltip>
          <TooltipTrigger asChild>
            <div className="text-right cursor-help">
              <p className="text-lg font-bold text-primary">{formatNumber(entry.score)}</p>
              <p className="text-[10px] text-muted-foreground">pts</p>
            </div>
          </TooltipTrigger>
          <TooltipContent side="left" className="w-52">
            <EngagementTooltipContent breakdown={entry.engagement_breakdown} />
          </TooltipContent>
        </Tooltip>
      </div>
    </TooltipProvider>
  )
}

function ScoreDistributionChart({ entries }: { entries: LeaderboardEntry[] }) {
  const data = entries.slice(0, 10).map((e) => ({
    name: e.user.display_name || e.user.email?.split('@')[0] || 'User',
    score: e.score,
  }))

  if (data.length === 0) return null

  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-base">Score Distribution</CardTitle>
      </CardHeader>
      <CardContent>
        <ResponsiveContainer width="100%" height={300}>
          <BarChart data={data} layout="vertical">
            <CartesianGrid strokeDasharray="3 3" horizontal={false} />
            <XAxis type="number" fontSize={12} />
            <YAxis type="category" dataKey="name" width={100} fontSize={11} />
            <RechartsTooltip formatter={(value: number) => [formatNumber(value), 'Points']} />
            <Bar dataKey="score" fill="#3b82f6" radius={[0, 4, 4, 0]} />
          </BarChart>
        </ResponsiveContainer>
      </CardContent>
    </Card>
  )
}

function EngagementBreakdownChart({ entries }: { entries: LeaderboardEntry[] }) {
  const data = entries.slice(0, 10).map((e) => ({
    name: e.user.display_name || e.user.email?.split('@')[0] || 'User',
    Drafts: e.engagement_breakdown?.drafts ?? 0,
    Published: e.engagement_breakdown?.published ?? 0,
    Amplifications: e.engagement_breakdown?.amplifications ?? 0,
    LinkedIn: (e.engagement_breakdown?.linkedin_likes ?? 0) +
              (e.engagement_breakdown?.linkedin_comments ?? 0) +
              (e.engagement_breakdown?.linkedin_shares ?? 0),
  }))

  if (data.length === 0) return null

  return (
    <Card>
      <CardHeader>
        <CardTitle className="text-base">Engagement Breakdown</CardTitle>
      </CardHeader>
      <CardContent>
        <ResponsiveContainer width="100%" height={350}>
          <BarChart data={data}>
            <CartesianGrid strokeDasharray="3 3" vertical={false} />
            <XAxis dataKey="name" fontSize={11} angle={-30} textAnchor="end" height={60} />
            <YAxis allowDecimals={false} fontSize={12} />
            <RechartsTooltip />
            <Legend />
            <Bar dataKey="Drafts" stackId="a" fill="#3b82f6" />
            <Bar dataKey="Published" stackId="a" fill="#10b981" />
            <Bar dataKey="Amplifications" stackId="a" fill="#8b5cf6" />
            <Bar dataKey="LinkedIn" stackId="a" fill="#f97316" />
          </BarChart>
        </ResponsiveContainer>
      </CardContent>
    </Card>
  )
}

export default function LeaderboardPage() {
  const { workspaceId } = useWorkspace()
  const currentUser = useAuthStore((s) => s.user)
  const [period, setPeriod] = useState('current_month')
  const [teamId, setTeamId] = useState<string>('')

  const leaderboardQuery = useQuery({
    queryKey: ['leaderboard', workspaceId, period, teamId],
    queryFn: () => leaderboardApi.get(workspaceId, period, teamId || undefined),
    enabled: !!workspaceId,
  })

  const teamsQuery = useQuery({
    queryKey: ['teams', workspaceId],
    queryFn: () => teamsApi.list(workspaceId),
    enabled: !!workspaceId,
  })

  const entries = leaderboardQuery.data || []
  const teams = teamsQuery.data || []
  const myEntry = entries.find((e) => e.user.id === currentUser?.id)

  return (
    <div className="space-y-6">
      <PageHeader
        title="Leaderboard"
        description="See who is making the biggest impact"
        action={
          <div className="flex items-center gap-2">
            <Select value={teamId || 'all'} onValueChange={(v) => setTeamId(v === 'all' ? '' : v)}>
              <SelectTrigger className="w-40">
                <SelectValue placeholder="All Teams" />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="all">All Teams</SelectItem>
                {teams.map((team) => (
                  <SelectItem key={team.id} value={team.id}>{team.name}</SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>
        }
      />

      {/* Period Tabs */}
      <Tabs value={period} onValueChange={setPeriod}>
        <TabsList>
          {PERIOD_TABS.map((tab) => (
            <TabsTrigger key={tab.value} value={tab.value}>
              {tab.label}
            </TabsTrigger>
          ))}
        </TabsList>
      </Tabs>

      {leaderboardQuery.isLoading ? (
        <LoadingSpinner />
      ) : entries.length === 0 ? (
        <EmptyState
          icon={Trophy}
          title="No leaderboard data yet"
          description="Start creating and publishing content to appear on the leaderboard."
        />
      ) : (
        <>
          {/* My Stats Card */}
          <MyStatsCard entry={myEntry as typeof myEntry & { streak?: UserStreak; achievements?: UserAchievement[]; emv_usd?: number; previous_rank?: number | null }} />

          <div className="grid gap-6 lg:grid-cols-3">
            {/* Rankings list */}
            <div className="lg:col-span-2 space-y-2">
              {entries.map((entry) => (
                <RankingRow
                  key={entry.rank}
                  entry={entry as typeof entry & { streak?: UserStreak; achievements?: UserAchievement[]; emv_usd?: number; previous_rank?: number | null }}
                  isCurrentUser={currentUser?.id === entry.user.id}
                />
              ))}
            </div>

            {/* Score Distribution */}
            <div>
              <ScoreDistributionChart entries={entries} />
            </div>
          </div>

          {/* Engagement Breakdown */}
          <EngagementBreakdownChart entries={entries} />
        </>
      )}
    </div>
  )
}
