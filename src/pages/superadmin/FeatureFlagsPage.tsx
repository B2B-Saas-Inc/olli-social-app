import { useState } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { Plus, X, ExternalLink } from 'lucide-react'
import { adminApi } from '@/api/admin'
import { Card, CardContent } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { Switch } from '@/components/ui/switch'
import { Slider } from '@/components/ui/slider'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import {
  Dialog, DialogContent, DialogDescription, DialogFooter,
  DialogHeader, DialogTitle, DialogTrigger
} from '@/components/ui/dialog'
import type { FeatureFlagDetail, FeatureFlagSummary } from '@/types/admin'

const POSTHOG_PROJECT_URL = 'https://us.posthog.com/project/259156/feature_flags'

export default function FeatureFlagsPage() {
  const queryClient = useQueryClient()
  const [showCreate, setShowCreate] = useState(false)
  const [selectedFlagId, setSelectedFlagId] = useState<string | null>(null)

  const [newName, setNewName] = useState('')
  const [newDesc, setNewDesc] = useState('')
  const [newEnabled, setNewEnabled] = useState(true)
  const [newPercentage, setNewPercentage] = useState(100)

  const flagsQ = useQuery({
    queryKey: ['admin', 'feature_flags'],
    queryFn: () => adminApi.listFeatureFlags(),
  })

  const flagDetailQ = useQuery({
    queryKey: ['admin', 'feature_flag', selectedFlagId],
    queryFn: () => adminApi.getFeatureFlag(selectedFlagId!),
    enabled: !!selectedFlagId,
  })

  const createMut = useMutation({
    mutationFn: (data: { name: string; description?: string; enabled: boolean; percentage?: number }) =>
      adminApi.createFeatureFlag(data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'feature_flags'] })
      toast.success('Feature flag created')
      setShowCreate(false)
      setNewName('')
      setNewDesc('')
      setNewEnabled(true)
      setNewPercentage(100)
    },
  })

  const updateMut = useMutation({
    mutationFn: ({ id, data }: { id: string; data: Parameters<typeof adminApi.updateFeatureFlag>[1] }) => adminApi.updateFeatureFlag(id, data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'feature_flags'] })
      queryClient.invalidateQueries({ queryKey: ['admin', 'feature_flag', selectedFlagId] })
      toast.success('Flag updated')
    },
  })

  const deleteMut = useMutation({
    mutationFn: (id: string) => adminApi.destroyFeatureFlag(id),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'feature_flags'] })
      setSelectedFlagId(null)
      toast.success('Flag deleted')
    },
  })

  const flags = flagsQ.data || []
  const detail: FeatureFlagDetail | undefined = flagDetailQ.data

  const getStatusBadge = (flag: FeatureFlagSummary) => {
    if (!flag.enabled) return <Badge variant="destructive">Disabled</Badge>
    if (flag.percentage && flag.percentage < 100) return <Badge className="bg-status-info-subtle text-status-info-text">Partial ({flag.percentage}%)</Badge>
    return <Badge variant="default">Enabled</Badge>
  }

  return (
    <div className="flex gap-4">
      <div className={`flex-1 ${selectedFlagId ? 'max-w-[55%]' : ''}`}>
        <div className="flex items-center justify-between mb-6">
          <div className="flex items-center gap-3">
            <h1 className="text-2xl font-bold">Feature Flags</h1>
            <a href={POSTHOG_PROJECT_URL} target="_blank" rel="noopener noreferrer" className="text-sm text-muted-foreground hover:text-foreground flex items-center gap-1">
              <ExternalLink className="h-3 w-3" /> PostHog
            </a>
          </div>
          <Dialog open={showCreate} onOpenChange={setShowCreate}>
            <DialogTrigger asChild>
              <Button><Plus className="h-4 w-4 mr-2" /> Create Flag</Button>
            </DialogTrigger>
            <DialogContent>
              <DialogHeader>
                <DialogTitle>Create Feature Flag</DialogTitle>
                <DialogDescription>Add a new feature flag. This creates the flag in PostHog.</DialogDescription>
              </DialogHeader>
              <div className="space-y-4 py-4">
                <div>
                  <Label>Name (slug format)</Label>
                  <Input value={newName} onChange={(e) => setNewName(e.target.value)} placeholder="e.g. ai_avatar" />
                </div>
                <div>
                  <Label>Description</Label>
                  <Textarea value={newDesc} onChange={(e) => setNewDesc(e.target.value)} placeholder="What does this flag control?" rows={2} />
                </div>
                <div className="flex items-center justify-between">
                  <Label>Default State</Label>
                  <div className="flex items-center gap-2">
                    <span className="text-sm text-muted-foreground">{newEnabled ? 'Enabled' : 'Disabled'}</span>
                    <Switch checked={newEnabled} onCheckedChange={setNewEnabled} />
                  </div>
                </div>
                <div>
                  <Label>Initial Rollout: {newPercentage}%</Label>
                  <div className="flex gap-2 mt-2">
                    {[0, 25, 50, 75, 100].map((v) => (
                      <Button key={v} variant={newPercentage === v ? 'default' : 'outline'} size="sm" onClick={() => setNewPercentage(v)}>{v}%</Button>
                    ))}
                  </div>
                </div>
              </div>
              <DialogFooter>
                <Button variant="outline" onClick={() => setShowCreate(false)}>Cancel</Button>
                <Button onClick={() => createMut.mutate({ name: newName, description: newDesc || undefined, enabled: newEnabled, percentage: newPercentage })} disabled={!newName.trim() || createMut.isPending}>
                  Create Flag
                </Button>
              </DialogFooter>
            </DialogContent>
          </Dialog>
        </div>

        <Card>
          <CardContent className="p-0">
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Name</TableHead>
                  <TableHead>Description</TableHead>
                  <TableHead>Status</TableHead>
                  <TableHead>Rollout</TableHead>
                  <TableHead>Enabled</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {flags.length === 0 ? (
                  <TableRow><TableCell colSpan={5} className="text-center text-muted-foreground py-8">No feature flags configured.</TableCell></TableRow>
                ) : (
                  flags.map((flag) => (
                    <TableRow
                      key={flag.id || flag.name}
                      className={`cursor-pointer hover:bg-muted/50 ${selectedFlagId === (flag.id || flag.name) ? 'bg-muted' : ''}`}
                      onClick={() => setSelectedFlagId(flag.id || flag.name)}
                    >
                      <TableCell className="font-medium font-mono text-sm">{flag.name}</TableCell>
                      <TableCell className="text-sm text-muted-foreground max-w-[200px] truncate">{flag.description || '--'}</TableCell>
                      <TableCell>{getStatusBadge(flag)}</TableCell>
                      <TableCell>{flag.percentage != null ? `${flag.percentage}%` : flag.enabled ? '100%' : '0%'}</TableCell>
                      <TableCell onClick={(e) => e.stopPropagation()}>
                        <Switch
                          checked={flag.enabled}
                          onCheckedChange={(v) => updateMut.mutate({ id: flag.id || flag.name, data: { enabled: v } })}
                          disabled={updateMut.isPending}
                        />
                      </TableCell>
                    </TableRow>
                  ))
                )}
              </TableBody>
            </Table>
          </CardContent>
        </Card>
      </div>

      {selectedFlagId && detail && (
        <div className="w-[45%] border-l border-border pl-4">
          <div className="flex items-center justify-between mb-4">
            <h2 className="text-lg font-semibold font-mono">{detail.name}</h2>
            <div className="flex items-center gap-2">
              {detail.posthog_url && (
                <a href={detail.posthog_url} target="_blank" rel="noopener noreferrer" className="text-sm text-muted-foreground hover:text-foreground flex items-center gap-1">
                  <ExternalLink className="h-3 w-3" /> PostHog
                </a>
              )}
              <button onClick={() => setSelectedFlagId(null)} className="text-muted-foreground hover:text-foreground">
                <X className="h-5 w-5" />
              </button>
            </div>
          </div>

          <Tabs defaultValue="settings">
            <TabsList>
              <TabsTrigger value="settings">Settings</TabsTrigger>
              <TabsTrigger value="audit">Audit Log</TabsTrigger>
            </TabsList>

            <TabsContent value="settings" className="mt-4 space-y-4">
              <Card>
                <CardContent className="p-4 space-y-4">
                  <div className="flex items-center justify-between">
                    <Label className="text-base">Enabled</Label>
                    <Switch
                      checked={detail.enabled}
                      onCheckedChange={(v) => updateMut.mutate({ id: selectedFlagId!, data: { enabled: v } })}
                    />
                  </div>
                  <div>
                    <Label>Rollout Percentage: {detail.percentage ?? (detail.enabled ? 100 : 0)}%</Label>
                    <Slider
                      value={[detail.percentage ?? (detail.enabled ? 100 : 0)]}
                      onValueChange={(v) => updateMut.mutate({ id: selectedFlagId!, data: { percentage: v[0] } })}
                      max={100}
                      step={5}
                      className="mt-2"
                    />
                  </div>
                  <div>
                    <Label>Description</Label>
                    <Textarea
                      defaultValue={detail.description || ''}
                      onBlur={(e) => {
                        if (e.target.value !== (detail.description || '')) {
                          updateMut.mutate({ id: selectedFlagId!, data: { description: e.target.value } })
                        }
                      }}
                      rows={2}
                    />
                  </div>
                  <div className="flex justify-end pt-2">
                    <Button variant="destructive" size="sm" onClick={() => { if (confirm(`Delete flag "${detail.name}"?`)) deleteMut.mutate(selectedFlagId!) }} disabled={deleteMut.isPending}>
                      Delete Flag
                    </Button>
                  </div>
                </CardContent>
              </Card>
              <p className="text-xs text-muted-foreground">
                For advanced targeting (workspace-specific overrides, user segments, percentage by group), manage this flag directly in{' '}
                <a href={detail.posthog_url || POSTHOG_PROJECT_URL} target="_blank" rel="noopener noreferrer" className="text-primary hover:underline">PostHog</a>.
              </p>
            </TabsContent>

            <TabsContent value="audit" className="mt-4">
              {(detail.audit_log || []).length === 0 ? (
                <p className="text-sm text-muted-foreground">No audit history.</p>
              ) : (
                <div className="space-y-3">
                  {(detail.audit_log || []).map((log) => (
                    <div key={log.id} className="border border-border rounded-lg p-3">
                      <div className="flex items-center justify-between mb-1">
                        <span className="text-sm font-medium">{log.action.replace(/_/g, ' ')}</span>
                        <span className="text-xs text-muted-foreground">{new Date(log.created_at).toLocaleString()}</span>
                      </div>
                      <p className="text-xs text-muted-foreground">
                        {Object.entries(log.changes || {}).map(([k, v]) => `${k}: ${String(v)}`).join(', ')}
                      </p>
                    </div>
                  ))}
                </div>
              )}
            </TabsContent>
          </Tabs>
        </div>
      )}
    </div>
  )
}
