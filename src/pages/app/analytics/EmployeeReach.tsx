import { Link } from 'react-router-dom'
import type { EmployeeReachEntry } from '@/types/analytics'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Badge } from '@/components/ui/badge'
import { formatDate, formatNumber, getInitials } from '@/lib/utils'

function name(entry: EmployeeReachEntry): string {
  return entry.user.display_name || 'Member'
}

/** A dash, not zero, for a number nobody could read. */
function Figure({ value }: { value: number | null }) {
  return <>{value == null ? '—' : formatNumber(value)}</>
}

function ConnectionNote({ entry }: { entry: EmployeeReachEntry }) {
  if (entry.connection === 'not_connected') {
    return <span className="text-xs text-muted-foreground">LinkedIn not connected</span>
  }
  if (entry.connection === 'reconnect') {
    return <span className="text-xs text-status-warning-text">Needs to reconnect LinkedIn</span>
  }
  return null
}

/**
 * Reach on each member's personal LinkedIn posts. LinkedIn gives a post's
 * impressions only to its author, so they are read through each member's own
 * connection: a member without one has no reach to show.
 */
export function EmployeeReach({ entries }: { entries: EmployeeReachEntry[] }) {
  if (entries.length === 0) return null

  const connected = entries.filter((entry) => entry.connection === 'connected').length
  const problems = entries.filter((entry) => entry.problem?.message)

  return (
    <Card>
      <CardHeader className="space-y-1">
        <CardTitle className="text-base">Employee reach on LinkedIn</CardTitle>
        <p className="text-sm text-muted-foreground">
          Impressions on each member&apos;s personal posts, read through their own LinkedIn connection.{' '}
          {connected} of {entries.length} members connected.{' '}
          {connected < entries.length && (
            <Link to="/settings?tab=integrations" className="text-primary underline">
              Connect LinkedIn
            </Link>
          )}
        </p>
      </CardHeader>
      <CardContent className="space-y-4">
        <div className="overflow-x-auto">
          <table className="w-full text-sm">
            <thead>
              <tr className="border-b text-left">
                <th className="pb-2 font-medium text-muted-foreground">Member</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Posts</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Impressions</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Members reached</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Engagement</th>
                <th className="pb-2 font-medium text-muted-foreground text-right" title="All their LinkedIn posts, native ones included">
                  All posts, 30 days
                </th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Followers</th>
                <th className="pb-2 font-medium text-muted-foreground text-right">Last read</th>
              </tr>
            </thead>
            <tbody>
              {entries.map((entry) => {
                const unread = entry.connection === 'not_connected' && entry.posts_read === 0
                return (
                  <tr key={entry.user.id} className="border-b last:border-0">
                    <td className="py-3">
                      <div className="flex items-center gap-3">
                        <Avatar className="h-8 w-8">
                          <AvatarImage src={entry.user.photo_url || undefined} alt="" />
                          <AvatarFallback className="text-xs">{getInitials(name(entry))}</AvatarFallback>
                        </Avatar>
                        <div className="min-w-0">
                          <p className="font-medium truncate">{name(entry)}</p>
                          <ConnectionNote entry={entry} />
                        </div>
                      </div>
                    </td>
                    <td className="py-3 text-right">
                      {formatNumber(entry.posts)}
                      {entry.posts_read < entry.posts && (
                        <span className="text-xs text-muted-foreground"> ({entry.posts_read} read)</span>
                      )}
                    </td>
                    <td className="py-3 text-right font-medium"><Figure value={unread ? null : entry.impressions} /></td>
                    <td className="py-3 text-right"><Figure value={unread ? null : entry.members_reached} /></td>
                    <td className="py-3 text-right">{formatNumber(entry.likes + entry.comments + entry.shares)}</td>
                    <td className="py-3 text-right"><Figure value={entry.profile_impressions_30d} /></td>
                    <td className="py-3 text-right"><Figure value={entry.followers} /></td>
                    <td className="py-3 text-right text-muted-foreground whitespace-nowrap">
                      {entry.last_read_at ? formatDate(entry.last_read_at) : 'Not yet'}
                    </td>
                  </tr>
                )
              })}
            </tbody>
          </table>
        </div>

        {problems.map((entry) => (
          <div key={entry.user.id} className="flex flex-wrap items-center gap-2 rounded-md border p-3 text-sm">
            <Badge variant={entry.problem?.failed ? 'destructive' : 'secondary'} className="text-xs">
              {name(entry)}
            </Badge>
            <span className="text-muted-foreground">
              {entry.problem?.failed ? 'The last read failed. ' : ''}
              {entry.problem?.message}
            </span>
          </div>
        ))}
      </CardContent>
    </Card>
  )
}
