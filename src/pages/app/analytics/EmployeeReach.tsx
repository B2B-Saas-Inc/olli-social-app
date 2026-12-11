import { Link } from 'react-router-dom'
import type { EmployeeReachEntry } from '@/types/analytics'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { formatDate, formatNumber, getInitials } from '@/lib/utils'

function name(entry: EmployeeReachEntry): string {
  return entry.user.display_name || 'Member'
}

/** "No reading", not zero, for a number nobody could read. */
function Figure({ value }: { value: number | null }) {
  return value == null ? <span className="text-text-secondary">No reading</span> : <>{formatNumber(value)}</>
}

function ConnectionNote({ entry }: { entry: EmployeeReachEntry }) {
  if (entry.connection === 'not_connected') {
    return <span className="text-xs text-text-secondary">LinkedIn not connected</span>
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
    <section aria-labelledby="employee-reach" className="space-y-3">
      <div className="space-y-1">
        <h2 id="employee-reach" className="text-xl font-semibold text-text-primary">Employee reach on LinkedIn</h2>
        <p className="max-w-[640px] text-text-secondary">
          Impressions on each member&apos;s personal posts, read through their own LinkedIn connection.{' '}
          {connected} of {entries.length} members connected.{' '}
          {connected < entries.length && (
            <Link to="/settings?tab=integrations" className="text-text-link underline">
              Connect LinkedIn
            </Link>
          )}
        </p>
      </div>
        <div className="overflow-x-auto">
          <table className="w-full min-w-[600px] text-sm">
            <caption className="sr-only">Reach on each member's personal LinkedIn posts</caption>
            <thead>
              <tr className="border-b border-border-default text-left text-text-secondary">
                <th scope="col" className="py-2 align-bottom font-medium">Member</th>
                <th scope="col" className="py-2 pl-2 align-bottom font-medium text-right">Posts</th>
                <th scope="col" className="py-2 pl-2 align-bottom font-medium text-right">Impressions</th>
                <th scope="col" className="py-2 pl-2 align-bottom font-medium text-right">Members reached</th>
                <th scope="col" className="py-2 pl-2 align-bottom font-medium text-right">Engagement</th>
                <th scope="col" className="py-2 pl-2 align-bottom font-medium text-right" title="All their LinkedIn posts, native ones included">
                  All posts, 30 days
                </th>
                <th scope="col" className="py-2 pl-2 align-bottom font-medium text-right">Followers</th>
                <th scope="col" className="py-2 pl-2 align-bottom font-medium text-right">Last read</th>
              </tr>
            </thead>
            <tbody>
              {entries.map((entry) => {
                const unread = entry.connection === 'not_connected' && entry.posts_read === 0
                return (
                  <tr key={entry.user.id} className="border-b border-border-subtle">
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
                    <td className="py-3 pl-2 text-right">
                      {formatNumber(entry.posts)}
                      {entry.posts_read < entry.posts && (
                        <span className="block text-xs text-text-secondary">{entry.posts_read} read</span>
                      )}
                    </td>
                    <td className="py-3 pl-2 text-right font-medium"><Figure value={unread ? null : entry.impressions} /></td>
                    <td className="py-3 pl-2 text-right"><Figure value={unread ? null : entry.members_reached} /></td>
                    <td className="py-3 pl-2 text-right">{formatNumber(entry.likes + entry.comments + entry.shares)}</td>
                    <td className="py-3 pl-2 text-right"><Figure value={entry.profile_impressions_30d} /></td>
                    <td className="py-3 pl-2 text-right"><Figure value={entry.followers} /></td>
                    <td className="py-3 pl-2 whitespace-nowrap text-right text-text-secondary">
                      {entry.last_read_at ? formatDate(entry.last_read_at) : 'Not yet'}
                    </td>
                  </tr>
                )
              })}
            </tbody>
          </table>
        </div>

        {problems.map((entry) => (
          <p key={entry.user.id} className="text-sm text-text-secondary">
            <span className="font-medium text-text-primary">{name(entry)}: </span>
            <span>
              {entry.problem?.failed ? 'The last read failed. ' : ''}
              {entry.problem?.message}
            </span>
          </p>
        ))}
    </section>
  )
}
