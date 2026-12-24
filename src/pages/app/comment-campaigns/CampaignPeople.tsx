import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { commentCampaignsApi, type CommentCampaign } from '@/api/commentCampaigns'
import { PersonAvatar } from '@/components/social/PersonAvatar'
import { Button } from '@/components/ui/button'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import { useWorkspace } from '@/hooks/useWorkspace'
import { checksFollow, statusLabel, waitsForReply } from '@/utils/commentCampaigns'

/** Each person who commented, and which steps Olli saw them do. */
export function CampaignPeople({ workspaceId, campaign }: { workspaceId: string; campaign: CommentCampaign }) {
  const { workspace } = useWorkspace()
  const [page, setPage] = useState(1)
  const people = useQuery({
    queryKey: ['comment-campaign-contacts', workspaceId, campaign.id, page],
    queryFn: () => commentCampaignsApi.contacts(workspaceId, campaign.id, page),
    refetchInterval: campaign.enabled ? 30_000 : false,
  })
  const contacts = people.data?.contacts ?? []
  const pages = people.data?.meta?.total_pages ?? 1
  const time = (value: string) =>
    new Intl.DateTimeFormat('en-US', { dateStyle: 'medium', timeStyle: 'short', timeZone: workspace?.time_zone }).format(new Date(value))

  return (
    <section aria-labelledby="campaign-people">
      <h2 id="campaign-people" className="text-lg font-semibold text-text-primary">People</h2>
      {people.isLoading ? <p className="py-4 text-sm text-text-secondary">Loading…</p>
        : people.isError ? <p role="alert" className="py-4 text-sm text-text-secondary">Could not load the people in this campaign.</p>
        : contacts.length === 0 ? <p className="py-4 text-sm text-text-secondary">No one has commented a keyword yet.</p>
        : (
          <Table>
            <TableHeader>
              <TableRow><TableHead>Person</TableHead><TableHead>Commented</TableHead><TableHead>Replied</TableHead><TableHead>Follows you</TableHead><TableHead>Result</TableHead></TableRow>
            </TableHeader>
            <TableBody>
              {contacts.map((c) => (
                <TableRow key={c.id}>
                  <TableCell className="font-medium">
                    <span className="flex items-center gap-3"><PersonAvatar name={c.name ?? c.id} />{c.name ?? 'Name not shared'}</span>
                  </TableCell>
                  <TableCell>{time(c.commented_at)}</TableCell>
                  <TableCell>{c.replied_at ? 'Yes' : waitsForReply(campaign, campaign.platform) ? 'Not yet' : 'Not asked'}</TableCell>
                  <TableCell>{c.followed === null ? (checksFollow(campaign, campaign.platform) ? 'Not known' : 'Not checked') : c.followed ? 'Yes' : 'No'}</TableCell>
                  <TableCell>
                    {statusLabel(c.status)}
                    {c.error && <span className="block text-sm text-text-secondary">{c.error}</span>}
                  </TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        )}
      {pages > 1 && (
        <div className="mt-3 flex items-center gap-3 text-sm text-text-secondary">
          <Button variant="outline" size="sm" disabled={page <= 1} onClick={() => setPage(page - 1)}>Previous</Button>
          <span>Page {page} of {pages}</span>
          <Button variant="outline" size="sm" disabled={page >= pages} onClick={() => setPage(page + 1)}>Next</Button>
        </div>
      )}
    </section>
  )
}
