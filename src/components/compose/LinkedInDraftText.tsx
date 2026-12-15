import { useEffect, useRef, useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { apiClient } from '@/api/client'
import { Textarea, type TextareaProps } from '@/components/ui/textarea'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { applyDisplayEdit, mentionIds, tagSelection, toDisplay, type MentionProfile } from '@/lib/mentions'

type Props = Omit<TextareaProps, 'value' | 'onChange'> & {
  workspaceId: string
  value: string
  change: (text: string) => void
}

export function LinkedInDraftText({ workspaceId, value, change, ...props }: Props) {
  const model = toDisplay(value)
  const revision = useRef(0)
  useEffect(() => {
    select([0, 0])
    setProfile('')
    setError('')
    return () => { revision.current++ }
  }, [workspaceId, value])
  const [range, select] = useState<[number, number]>([0, 0])
  const [profile, setProfile] = useState('')
  const [saving, setSaving] = useState(false)
  const [error, setError] = useState('')
  const [from, to] = range
  const name = model.text.slice(from, to)
  const ids = mentionIds(value)
  const path = `/workspaces/${workspaceId}/mentions`
  const directory = useQuery({
    queryKey: ['linkedin-draft-tags', workspaceId, ids],
    enabled: ids.length > 0,
    queryFn: async () => (await apiClient.get<{ data: MentionProfile[] }>(path, { params: { ids: ids.join(',') } })).data.data,
  })
  async function tag() {
    const original = revision.current
    setSaving(true)
    setError('')
    try {
      const response = await apiClient.post<{ data: MentionProfile }>(path, { key: 'linkedin', name, profile: profile.trim() })
      if (revision.current !== original) return
      change(tagSelection(value, from, to, response.data.data))
      setProfile('')
      select([0, 0])
    } catch {
      if (revision.current !== original) return
      setError('Could not verify that name and LinkedIn link. The text is unchanged.')
    } finally {
      setSaving(false)
    }
  }
  return <>
    <Textarea {...props} value={model.text} readOnly={saving}
      onSelect={({ currentTarget: el }) => { select([el.selectionStart, el.selectionEnd]); setError(''); setProfile('') }}
      onChange={({ currentTarget: el }) => change(applyDisplayEdit(value, el.value, el.selectionStart))} />
    {ids.length > 0 && <p className="text-sm" aria-live="polite">
      LinkedIn tags: {model.mentions.map(({ id, name }) => {
        const record = directory.data?.find(p => p.id === id && p.name === name)
        return record?.identities.linkedin_urn ? '@' + name : name + (directory.isFetching ? ' (checking)' : ' (unverified)')
      }).join(', ')}
    </p>}
    <p className="text-xs text-muted-foreground">Select a person or company name in the draft to add a LinkedIn tag.</p>
    {name && name.trim() === name && name.length <= 120 && !name.includes('\n') &&
      !model.mentions.some(m => m.start < to && m.end > from) &&
      <div className="space-y-2">
        <label className="text-sm">LinkedIn link for {name}
          <Input type="url" value={profile} disabled={saving} placeholder="https://www.linkedin.com/…" onChange={e => setProfile(e.target.value)} />
        </label>
        <Button type="button" disabled={!profile.trim() || saving} onClick={tag}>{saving ? 'Checking…' : 'Verify and tag'}</Button>
        {error && <p role="alert">{error}</p>}
      </div>}
  </>
}
