import { MediaAttachment } from './MediaAttachment'
import type { Version } from '@/lib/composer'

export function YoutubeOptions({ workspaceId, value, change, visibilities }: {
  workspaceId: string; value: Version; change: (patch: Partial<Version>) => void; visibilities: string[]
}) {
  return <fieldset className="space-y-3 rounded-md border p-3">
    <legend className="px-1 text-sm font-medium">YouTube video details</legend>
    <label className="block text-sm">Visibility
      <select className="ml-2 rounded border p-1" value={value.visibility ?? 'private'}
        onChange={e => change({ visibility: e.target.value as Version['visibility'] })}>
        {visibilities.map(item => <option key={item} value={item}>{item}</option>)}
      </select>
    </label>
    <label className="block text-sm">Is this video made for kids?
      <select className="ml-2 rounded border p-1" value={String(value.made_for_kids ?? '')}
        onChange={e => change({ made_for_kids: e.target.value === '' ? undefined : e.target.value === 'true' })}>
        <option value="">Choose an audience</option><option value="true">Yes</option><option value="false">No</option>
      </select>
    </label>
    <fieldset><legend className="text-sm">Custom thumbnail (optional)</legend>
      <p className="mb-2 text-xs text-muted-foreground">JPEG or PNG, up to 2 MB. Without a thumbnail, YouTube chooses one.</p>
      <MediaAttachment workspaceId={workspaceId} value={value.thumbnail ?? null} onChange={thumbnail => change({ thumbnail })} thumbnail />
    </fieldset>
    <p className="text-xs text-muted-foreground">The upload starts at the scheduled time. YouTube processes the video before it can be watched.</p>
  </fieldset>
}
