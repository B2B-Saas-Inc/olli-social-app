import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import {
  Trophy, ArrowUp, ArrowDown, Minus, Medal, Star,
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
import {
  Tooltip, TooltipContent, TooltipProvider, TooltipTrigger,
} from '@/components/ui/tooltip'
import { cn, getInitials, formatNumber } from '@/lib/utils'

const PERIOD_OPTIONS = [
  { value: 'current_week', label: 'This Week' },
  { value: 'current_month', label: 'This Month' },
  { value: 'last_month', label: 'Last Month' },
  { value: 'all_time', label: 'All Time' },
]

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

function EngagementTooltipContent({ breakdown }: { breakdown: LeaderboardEntry['engagement_breakdown'] }) {
  if (!breakdown) return null

  const items = [
    { label: 'Drafts', value: breakdown.drafts, multiplier: '1pt' },
    { label: 'Published', value: breakdown.published, multiplier: '3pt' },
    { label: 'Amplifications', value: breakdown.amplifications, multiplier: '2pt' },
    { label: 'LinkedIn Likes', value: breakdown.linkedin_likes, multiplier: '1pt' },
    { label: 'LinkedIn Comments', value: breakdown.linkedin_comments, multiplier: '2pt' },
    { label: 'LinkedIn Shares', value: breakdown.linkedin_shares, multiplier: '3pt' },
  ]

  return (
    <div className="space-y-1 text-xs">
      <p className="font-semibold mb-1">Score Breakdown</p>
      {items.map((item) => (
        <div key={item.label} className="flex justify-between gap-4">
          <span>{item.label} x{item.multiplier}</span>
          <span className="font-medium">{formatNumber(item.value)}</span>
        </div>
      ))}
    </div>
  )
}

function MyStatsCard({ entry }: { entry: LeaderboardEntry | undefined }) {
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
              <p className="text-sm text-muted-foreground">Your Rank</p>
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
          </div>
        </div>
      </CardContent>
    </Card>
  )
}

function RankingRow({
  entry,
  isCurrentUser,
}: {
  entry: LeaderboardEntry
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
        <RankBadge rank={entry.rank} />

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
          </div>
          <p className="text-xs text-muted-foreground truncate">{entry.user.email}</p>
        </div>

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
            <Select value={period} onValueChange={setPeriod}>
              <SelectTrigger className="w-40">
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {PERIOD_OPTIONS.map((o) => (
                  <SelectItem key={o.value} value={o.value}>{o.label}</SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>
        }
      />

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
          <MyStatsCard entry={myEntry} />

          <div className="grid gap-6 lg:grid-cols-3">
            {/* Rankings list */}
            <div className="lg:col-span-2 space-y-2">
              {entries.map((entry) => (
                <RankingRow
                  key={entry.rank}
                  entry={entry}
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
