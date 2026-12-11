import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useAuthStore } from '@/stores/authStore'
import { leaderboardApi, type LeaderboardEntry } from '@/api/leaderboard'
import { teamsApi } from '@/api/teams'
import { PageHeader } from '@/components/shared/PageHeader'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { cn, getInitials, formatNumber } from '@/lib/utils'
import { counted, leaderboardSentence, rankLine, type LeaderboardPeriod } from '@/utils/tabSentences'

const PERIODS: { value: LeaderboardPeriod; label: string }[] = [
  { value: 'current_week', label: 'This week' },
  { value: 'current_month', label: 'This month' },
  { value: 'all_time', label: 'All time' },
]

const name = (entry: LeaderboardEntry) => entry.user.display_name || entry.user.email

// Each source's points, with how many things earned them underneath (spec 5.7).
function sources(entry: LeaderboardEntry) {
  const b = entry.engagement_breakdown
  const points = b.points
  const impressions = b.linkedin_impressions ?? 0
  return [
    { key: 'drafts', label: 'Drafts', points: points?.drafts ?? b.drafts, detail: counted(b.drafts, 'draft') },
    { key: 'published', label: 'Published', points: points?.published ?? b.published * 3, detail: counted(b.published, 'post') },
    { key: 'amplifications', label: 'Amplifications', points: points?.amplifications ?? 0, detail: counted(b.amplifications, 'action') },
    {
      key: 'linkedin',
      label: 'LinkedIn',
      points: points?.linkedin ?? b.linkedin_likes + b.linkedin_comments * 2 + b.linkedin_shares * 3,
      detail: impressions > 0 ? `from reactions and ${formatNumber(impressions)} impressions` : 'from likes, comments, shares',
    },
  ]
}

function MemberCell({ entry, you }: { entry: LeaderboardEntry; you: boolean }) {
  return (
    <div className="flex min-w-0 items-center gap-3">
      <Avatar className="h-7 w-7 border border-border-subtle">
        <AvatarImage src={entry.user.photo_url || undefined} alt="" />
        <AvatarFallback className="text-[11px]">{getInitials(name(entry))}</AvatarFallback>
      </Avatar>
      <span className="truncate font-medium text-text-primary">{name(entry)}</span>
      {you && <span className="text-sm text-text-secondary">You</span>}
    </div>
  )
}

function ScoreCell({ score, top }: { score: number; top: number }) {
  const width = top > 0 ? Math.max(2, Math.round((score / top) * 100)) : 0
  return (
    <div className="flex items-center gap-3">
      <div className="h-2.5 w-[180px] max-w-[40vw]" aria-hidden>
        <div className="h-full rounded-sm bg-fill-brand" style={{ width: `${width}%` }} />
      </div>
      <span className="font-semibold tabular-nums text-text-primary">{formatNumber(score)}</span>
      <span className="text-sm text-text-secondary">pts</span>
    </div>
  )
}

export default function LeaderboardPage() {
  const { workspaceId } = useWorkspace()
  const currentUser = useAuthStore((s) => s.user)
  const [period, setPeriod] = useState<LeaderboardPeriod>('current_month')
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
  const scored = entries.filter((e) => e.score > 0).length
  const top = Math.max(0, ...entries.map((e) => e.score))

  return (
    <div>
      <PageHeader
        title="Leaderboard"
        description={leaderboardQuery.isLoading ? 'Who is making the biggest impact.' : leaderboardSentence(scored, period)}
        action={
          <>
            <div role="group" aria-label="Period" className="inline-flex rounded-md bg-surface-muted p-1">
              {PERIODS.map((option) => (
                <button
                  key={option.value}
                  type="button"
                  aria-pressed={period === option.value}
                  onClick={() => setPeriod(option.value)}
                  className={cn(
                    'min-h-9 rounded px-3 text-sm text-text-secondary transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring',
                    period === option.value && 'bg-surface-raised font-medium text-text-primary shadow-sm',
                  )}
                >
                  {option.label}
                </button>
              ))}
            </div>
            <Select value={teamId || 'all'} onValueChange={(v) => setTeamId(v === 'all' ? '' : v)}>
              <SelectTrigger className="w-40" aria-label="Team">
                <SelectValue placeholder="All teams" />
              </SelectTrigger>
              <SelectContent>
                <SelectItem value="all">All teams</SelectItem>
                {teams.map((team) => (
                  <SelectItem key={team.id} value={team.id}>{team.name}</SelectItem>
                ))}
              </SelectContent>
            </Select>
          </>
        }
      />

      {leaderboardQuery.isLoading ? (
        <p className="text-text-tertiary">Loading the leaderboard…</p>
      ) : leaderboardQuery.isError ? (
        <p className="text-text-secondary">The leaderboard could not be loaded. Reload the page to try again.</p>
      ) : entries.length === 0 ? (
        <p className="text-text-secondary">Nobody is on the leaderboard yet. Drafts, published posts and amplifications all earn points.</p>
      ) : (
        <div className="space-y-8">
          {myEntry && (
            <div className="flex items-center gap-4">
              <p className="text-6xl font-bold leading-none tracking-tight text-text-primary" aria-hidden>#{myEntry.rank}</p>
              <p className="max-w-[260px] text-text-secondary">
                <span className="sr-only">You are number {myEntry.rank}. </span>
                {rankLine(myEntry.score, myEntry.trend, period)}
              </p>
            </div>
          )}

          <div>
            {/* Wide screens: one table, a column per source. */}
            <table className="hidden w-full border-t border-border-default text-sm md:table">
              <caption className="sr-only">Ranking, with each member's points by source</caption>
              <thead>
                <tr className="border-b border-border-default text-left text-text-secondary">
                  <th scope="col" className="py-3 pr-4 font-medium">Rank</th>
                  <th scope="col" className="py-3 pr-4 font-medium">Member</th>
                  <th scope="col" className="py-3 pr-4 font-medium">Score</th>
                  {sources(entries[0]).map((source) => (
                    <th key={source.key} scope="col" className="py-3 pl-4 text-right font-medium">{source.label}</th>
                  ))}
                </tr>
              </thead>
              <tbody>
                {entries.map((entry) => {
                  const you = entry.user.id === currentUser?.id
                  return (
                    <tr key={entry.user.id} className={cn('border-b border-border-subtle', you && 'bg-fill-brand-subtle')} aria-current={you ? 'true' : undefined}>
                      <td className="py-3 pr-4 text-center font-semibold tabular-nums">{entry.rank}</td>
                      <td className="max-w-[240px] py-3 pr-4"><MemberCell entry={entry} you={you} /></td>
                      <td className="py-3 pr-4"><ScoreCell score={entry.score} top={top} /></td>
                      {sources(entry).map((source) => (
                        <td key={source.key} className="py-3 pl-4 text-right">
                          <span className="block tabular-nums text-text-primary">{formatNumber(source.points)}</span>
                          <span className="block text-text-secondary">{source.detail}</span>
                        </td>
                      ))}
                    </tr>
                  )
                })}
              </tbody>
            </table>

            {/* Narrow screens: one block per member, the sources as a line. */}
            <ol className="border-t border-border-default md:hidden" aria-label="Ranking">
              {entries.map((entry) => {
                const you = entry.user.id === currentUser?.id
                return (
                  <li key={entry.user.id} className={cn('space-y-2 border-b border-border-subtle px-1 py-3', you && 'bg-fill-brand-subtle')}>
                    <div className="flex items-center gap-3">
                      <span className="w-6 text-center font-semibold tabular-nums">{entry.rank}</span>
                      <MemberCell entry={entry} you={you} />
                    </div>
                    <div className="pl-9"><ScoreCell score={entry.score} top={top} /></div>
                    <p className="pl-9 text-sm text-text-secondary">
                      {sources(entry).map((s) => `${s.label} ${formatNumber(s.points)}`).join(' · ')}
                    </p>
                  </li>
                )
              })}
            </ol>

            <p className="mt-3 max-w-[560px] text-sm text-text-secondary">
              Points: a draft is 1 and a published post 3. Amplifying a colleague's post earns 1 for a like, 2 for a
              comment and 3 for a repost, or 1 for a share you report yourself. On your own LinkedIn posts a like is 1, a
              comment 2 and a share 3, plus 1 for every {formatNumber(entries[0].engagement_breakdown.impressions_per_point ?? 100)} impressions.
            </p>
          </div>
        </div>
      )}
    </div>
  )
}
