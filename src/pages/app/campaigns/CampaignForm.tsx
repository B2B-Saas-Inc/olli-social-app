import { useState } from 'react'
import { useQuery } from '@tanstack/react-query'
import { Trash2, Plus, X } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Textarea } from '@/components/ui/textarea'
import { Label } from '@/components/ui/label'
import { Badge } from '@/components/ui/badge'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { icpsApi, industriesApi } from '@/api/targeting'
import { teamsApi } from '@/api/teams'
import { productsApi } from '@/api/products'
import type { Campaign, CreateCampaignInput, CampaignLengthType, CampaignPlatform } from '@/types'

// ── Helpers ──

function computeEndDate(startDate: string, type: CampaignLengthType): string | null {
  if (!startDate || type === 'evergreen' || type === 'custom' || type === 'days') return null
  const d = new Date(startDate)
  switch (type) {
    case 'end_of_week': {
      const day = d.getDay()
      const diff = 7 - day
      d.setDate(d.getDate() + diff)
      break
    }
    case 'end_of_month':
      d.setMonth(d.getMonth() + 1, 0)
      break
    case 'end_of_quarter': {
      const q = Math.floor(d.getMonth() / 3)
      d.setMonth((q + 1) * 3, 0)
      break
    }
    case 'end_of_year':
      d.setMonth(11, 31)
      break
  }
  return d.toISOString().split('T')[0]!
}

function getSnippetType(text: string): 'exact' | 'theme' {
  const t = text.trim()
  return t.startsWith('"') && t.endsWith('"') ? 'exact' : 'theme'
}

function extractVariables(text: string): string[] {
  const matches = text.match(/\{\{([^}]+)\}\}/g) || []
  return matches.map((m) => m.replace(/\{\{|\}\}/g, '').trim())
}

const PLATFORMS: { value: CampaignPlatform; label: string }[] = [
  { value: 'linkedin', label: 'LinkedIn' },
  { value: 'twitter', label: 'Twitter/X' },
  { value: 'instagram', label: 'Instagram' },
  { value: 'facebook', label: 'Facebook' },
  { value: 'tiktok', label: 'TikTok' },
  { value: 'slack', label: 'Slack' },
]

const LENGTH_OPTIONS: { value: CampaignLengthType; label: string }[] = [
  { value: 'evergreen', label: 'Evergreen (no end date)' },
  { value: 'custom', label: 'Custom dates' },
  { value: 'end_of_week', label: 'Until end of week' },
  { value: 'end_of_month', label: 'Until end of month' },
  { value: 'end_of_quarter', label: 'Until end of quarter' },
  { value: 'end_of_year', label: 'Until end of year' },
  { value: 'days', label: 'X days from start' },
]

// ── MultiSelect ──

function MultiCheckboxList({
  items,
  selectedIds,
  onToggle,
}: {
  items: { id: string; name: string }[]
  selectedIds: string[]
  onToggle: (id: string) => void
}) {
  if (items.length === 0) return <p className="text-xs text-muted-foreground">None available</p>
  return (
    <div className="space-y-1 max-h-32 overflow-y-auto border rounded p-2">
      {items.map((item) => (
        <label key={item.id} className="flex items-center gap-2 text-sm cursor-pointer">
          <input
            type="checkbox"
            checked={selectedIds.includes(item.id)}
            onChange={() => onToggle(item.id)}
            className="accent-primary"
          />
          {item.name}
        </label>
      ))}
    </div>
  )
}

// ── Props ──

interface CampaignFormProps {
  initial?: Partial<Campaign>
  onSubmit: (data: CreateCampaignInput) => void
  loading: boolean
  onCancel: () => void
  workspaceId: string
}

// ── Component ──

export function CampaignForm({ initial, onSubmit, loading, onCancel, workspaceId }: CampaignFormProps) {
  const [title, setTitle] = useState(initial?.title ?? '')
  const [description, setDescription] = useState(initial?.description ?? '')
  const [purpose, setPurpose] = useState<string>(initial?.purpose ?? '')
  const [status, setStatus] = useState<string>(initial?.status ?? 'draft')
  const [lengthType, setLengthType] = useState<CampaignLengthType>(
    initial?.campaign_length_type ?? 'evergreen'
  )
  const [startDate, setStartDate] = useState(initial?.start_date ?? '')
  const [customEndDate, setCustomEndDate] = useState(initial?.end_date ?? '')
  const [durationDays, setDurationDays] = useState<string>(
    initial?.campaign_duration_days?.toString() ?? ''
  )
  const [snippets, setSnippets] = useState<string[]>(
    initial?.messaging_snippets?.map((s) => s.text) ?? []
  )
  const [selectedPlatforms, setSelectedPlatforms] = useState<CampaignPlatform[]>(
    initial?.platforms ?? []
  )
  const [tags, setTags] = useState<string[]>(initial?.tags ?? [])
  const [tagInput, setTagInput] = useState('')
  const [selectedTeamIds, setSelectedTeamIds] = useState<string[]>(
    initial?.teams?.map((t) => t.id) ?? []
  )
  const [selectedProductIds, setSelectedProductIds] = useState<string[]>(
    initial?.products?.map((p) => p.id) ?? []
  )
  const [selectedIcpIds, setSelectedIcpIds] = useState<string[]>(
    initial?.icps?.map((i) => i.id) ?? []
  )
  const [selectedIndustryIds, setSelectedIndustryIds] = useState<string[]>(
    initial?.industries?.map((i) => i.id) ?? []
  )

  const icpsQuery = useQuery({ queryKey: ['icps', workspaceId], queryFn: () => icpsApi.list(workspaceId), enabled: !!workspaceId })
  const industriesQuery = useQuery({ queryKey: ['industries', workspaceId], queryFn: () => industriesApi.list(workspaceId), enabled: !!workspaceId })
  const teamsQuery = useQuery({ queryKey: ['teams', workspaceId], queryFn: () => teamsApi.list(workspaceId), enabled: !!workspaceId })
  // Settings > Products caches the whole response under this key, so the list is picked out with select.
  const productsQuery = useQuery({ queryKey: ['products', workspaceId], queryFn: () => productsApi.list(workspaceId), select: (r) => r.products, enabled: !!workspaceId })

  const toggle = (id: string, setter: React.Dispatch<React.SetStateAction<string[]>>) => {
    setter((prev) => prev.includes(id) ? prev.filter((x) => x !== id) : [...prev, id])
  }

  const togglePlatform = (value: CampaignPlatform) => {
    setSelectedPlatforms((prev) =>
      prev.includes(value) ? prev.filter((p) => p !== value) : [...prev, value]
    )
  }

  const addTag = (val: string) => {
    const tag = val.trim().toLowerCase()
    if (tag && !tags.includes(tag)) setTags((prev) => [...prev, tag])
    setTagInput('')
  }

  const handleTagKeyDown = (e: React.KeyboardEvent<HTMLInputElement>) => {
    if (e.key === 'Enter' || e.key === ',') {
      e.preventDefault()
      addTag(tagInput)
    }
  }

  const computedEndDate = lengthType !== 'evergreen' && lengthType !== 'custom' && lengthType !== 'days'
    ? computeEndDate(startDate, lengthType)
    : null

  const handleSubmit = (e: React.FormEvent) => {
    e.preventDefault()
    if (!title.trim()) return

    let endDate: string | undefined
    if (lengthType === 'evergreen') {
      endDate = undefined
    } else if (lengthType === 'custom') {
      endDate = customEndDate || undefined
    } else if (lengthType === 'days') {
      if (startDate && durationDays) {
        const d = new Date(startDate)
        d.setDate(d.getDate() + Number(durationDays))
        endDate = d.toISOString().split('T')[0]
      }
    } else {
      endDate = computeEndDate(startDate, lengthType) || undefined
    }

    onSubmit({
      title: title.trim(),
      description: description.trim() || undefined,
      purpose: purpose || undefined,
      status,
      campaign_length_type: lengthType,
      campaign_duration_days: lengthType === 'days' && durationDays ? Number(durationDays) : undefined,
      start_date: startDate || undefined,
      end_date: endDate,
      messaging_snippets: snippets.filter((s) => s.trim()).map((s) => ({ text: s })),
      platforms: selectedPlatforms,
      tags,
      team_ids: selectedTeamIds,
      product_ids: selectedProductIds,
      icp_ids: selectedIcpIds,
      industry_ids: selectedIndustryIds,
    })
  }

  return (
    <form onSubmit={handleSubmit} className="space-y-6">

      {/* Section 1 — Basic Info */}
      <div className="space-y-4">
        <h3 className="text-sm font-semibold text-muted-foreground uppercase tracking-wide">Basic Info</h3>
        <div className="space-y-2">
          <Label>Title *</Label>
          <Input value={title} onChange={(e) => setTitle(e.target.value)} placeholder="Campaign title" required />
        </div>
        <div className="space-y-2">
          <Label>Description</Label>
          <Textarea value={description} onChange={(e) => setDescription(e.target.value)} placeholder="What is this campaign about?" rows={3} />
        </div>
        <div className="grid gap-4 sm:grid-cols-2">
          <div className="space-y-2">
            <Label>Purpose</Label>
            <Select value={purpose} onValueChange={setPurpose}>
              <SelectTrigger><SelectValue placeholder="Select purpose" /></SelectTrigger>
              <SelectContent>
                <SelectItem value="awareness">Awareness</SelectItem>
                <SelectItem value="engagement">Engagement</SelectItem>
                <SelectItem value="conversion">Conversion</SelectItem>
                <SelectItem value="nurture">Nurture</SelectItem>
              </SelectContent>
            </Select>
          </div>
          <div className="space-y-2">
            <Label>Status</Label>
            <Select value={status} onValueChange={setStatus}>
              <SelectTrigger><SelectValue /></SelectTrigger>
              <SelectContent>
                <SelectItem value="draft">Draft</SelectItem>
                <SelectItem value="active">Active</SelectItem>
                <SelectItem value="completed">Completed</SelectItem>
                <SelectItem value="archived">Archived</SelectItem>
              </SelectContent>
            </Select>
          </div>
        </div>
      </div>

      {/* Section 2 — Campaign Length */}
      <div className="space-y-4">
        <h3 className="text-sm font-semibold text-muted-foreground uppercase tracking-wide">Campaign Length</h3>
        <div className="space-y-2">
          <Label>Length Type</Label>
          <Select value={lengthType} onValueChange={(v) => setLengthType(v as CampaignLengthType)}>
            <SelectTrigger><SelectValue /></SelectTrigger>
            <SelectContent>
              {LENGTH_OPTIONS.map((opt) => (
                <SelectItem key={opt.value} value={opt.value}>{opt.label}</SelectItem>
              ))}
            </SelectContent>
          </Select>
        </div>
        <div className="space-y-2">
          <Label>Start Date</Label>
          <Input type="date" value={startDate} onChange={(e) => setStartDate(e.target.value)} />
        </div>
        {lengthType === 'custom' && (
          <div className="space-y-2">
            <Label>End Date</Label>
            <Input type="date" value={customEndDate} onChange={(e) => setCustomEndDate(e.target.value)} />
          </div>
        )}
        {lengthType === 'days' && (
          <div className="space-y-2">
            <Label>Duration (days)</Label>
            <Input type="number" min={1} value={durationDays} onChange={(e) => setDurationDays(e.target.value)} placeholder="e.g. 30" />
          </div>
        )}
        {computedEndDate && (
          <p className="text-xs text-muted-foreground">Computed end date: <span className="font-medium">{computedEndDate}</span></p>
        )}
      </div>

      {/* Section 3 — Targeting */}
      <div className="space-y-4">
        <h3 className="text-sm font-semibold text-muted-foreground uppercase tracking-wide">Targeting</h3>
        <div className="grid gap-4 sm:grid-cols-2">
          <div className="space-y-2">
            <Label>ICPs</Label>
            <MultiCheckboxList
              items={icpsQuery.data ?? []}
              selectedIds={selectedIcpIds}
              onToggle={(id) => toggle(id, setSelectedIcpIds)}
            />
          </div>
          <div className="space-y-2">
            <Label>Industries</Label>
            <MultiCheckboxList
              items={industriesQuery.data ?? []}
              selectedIds={selectedIndustryIds}
              onToggle={(id) => toggle(id, setSelectedIndustryIds)}
            />
          </div>
        </div>
      </div>

      {/* Section 4 — Teams & Products */}
      <div className="space-y-4">
        <h3 className="text-sm font-semibold text-muted-foreground uppercase tracking-wide">Teams & Products</h3>
        <div className="grid gap-4 sm:grid-cols-2">
          <div className="space-y-2">
            <Label>Teams</Label>
            <MultiCheckboxList
              items={teamsQuery.data ?? []}
              selectedIds={selectedTeamIds}
              onToggle={(id) => toggle(id, setSelectedTeamIds)}
            />
          </div>
          <div className="space-y-2">
            <Label>Products</Label>
            <MultiCheckboxList
              items={productsQuery.data ?? []}
              selectedIds={selectedProductIds}
              onToggle={(id) => toggle(id, setSelectedProductIds)}
            />
          </div>
        </div>
      </div>

      {/* Section 5 — Target Platforms */}
      <div className="space-y-4">
        <h3 className="text-sm font-semibold text-muted-foreground uppercase tracking-wide">Target Platforms</h3>
        <div className="grid grid-cols-2 gap-2 sm:grid-cols-3">
          {PLATFORMS.map((p) => (
            <label key={p.value} className="flex items-center gap-2 text-sm cursor-pointer">
              <input
                type="checkbox"
                checked={selectedPlatforms.includes(p.value)}
                onChange={() => togglePlatform(p.value)}
                className="accent-primary"
              />
              {p.label}
            </label>
          ))}
        </div>
      </div>

      {/* Section 6 — Messaging Snippets */}
      <div className="space-y-4">
        <h3 className="text-sm font-semibold text-muted-foreground uppercase tracking-wide">Messaging Snippets</h3>
        <div className="space-y-3">
          {snippets.map((snippet, i) => {
            const type = getSnippetType(snippet)
            const variables = extractVariables(snippet)
            return (
              <div key={i} className="border rounded-md p-3 space-y-2">
                <div className="flex items-center gap-2">
                  <Badge variant={type === 'exact' ? 'default' : 'secondary'} className="text-xs">
                    {type === 'exact' ? 'Exact Language' : 'Theme'}
                  </Badge>
                  <Button
                    type="button"
                    variant="ghost"
                    size="icon"
                    className="h-6 w-6 ml-auto hover:text-destructive"
                    onClick={() => setSnippets((prev) => prev.filter((_, idx) => idx !== i))}
                  >
                    <Trash2 className="h-3 w-3" />
                  </Button>
                </div>
                <Textarea
                  value={snippet}
                  onChange={(e) => {
                    const next = [...snippets]
                    next[i] = e.target.value
                    setSnippets(next)
                  }}
                  placeholder={`"Use exact quoted language" or describe a theme`}
                  rows={2}
                  className="text-sm"
                />
                {variables.length > 0 && (
                  <p className="text-xs text-muted-foreground">
                    Variables:{' '}
                    {variables.map((v) => (
                      <code key={v} className="bg-muted px-1 rounded mx-0.5">{`{{${v}}}`}</code>
                    ))}
                  </p>
                )}
              </div>
            )
          })}
          <Button
            type="button"
            variant="outline"
            size="sm"
            onClick={() => setSnippets((prev) => [...prev, ''])}
          >
            <Plus className="mr-2 h-3 w-3" />
            Add Snippet
          </Button>
        </div>
      </div>

      {/* Section 7 — Tags */}
      <div className="space-y-4">
        <h3 className="text-sm font-semibold text-muted-foreground uppercase tracking-wide">Tags</h3>
        <div className="space-y-2">
          {tags.length > 0 && (
            <div className="flex flex-wrap gap-1">
              {tags.map((tag) => (
                <Badge key={tag} variant="secondary" className="gap-1">
                  {tag}
                  <button type="button" onClick={() => setTags((prev) => prev.filter((t) => t !== tag))}>
                    <X className="h-3 w-3" />
                  </button>
                </Badge>
              ))}
            </div>
          )}
          <Input
            value={tagInput}
            onChange={(e) => setTagInput(e.target.value)}
            onKeyDown={handleTagKeyDown}
            onBlur={() => tagInput.trim() && addTag(tagInput)}
            placeholder="Type tag and press Enter"
          />
          <p className="text-xs text-muted-foreground">Press Enter or comma to add a tag</p>
        </div>
      </div>

      {/* Actions */}
      <div className="flex gap-2 pt-2">
        <Button type="submit" disabled={!title.trim() || loading}>
          {loading ? 'Saving...' : initial?.id ? 'Save Changes' : 'Create Campaign'}
        </Button>
        <Button type="button" variant="outline" onClick={onCancel}>Cancel</Button>
      </div>
    </form>
  )
}
