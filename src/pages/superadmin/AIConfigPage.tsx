import { useState, useEffect } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { CheckCircle, XCircle, Loader2, Plus, Pencil, Trash2 } from 'lucide-react'
import { adminApi } from '@/api/admin'
import {
  useAdminComposePrompts,
  useCreateAdminComposePrompt,
  useUpdateAdminComposePrompt,
  useDeleteAdminComposePrompt,
} from '@/hooks/useComposePrompts'
import type {
  ComposePrompt,
  ComposePromptCategory,
  CreateComposePromptInput,
} from '@/api/composePrompts'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Switch } from '@/components/ui/switch'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import {
  Dialog, DialogContent, DialogHeader, DialogTitle, DialogFooter,
} from '@/components/ui/dialog'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import type { AIConfig, AITestResult } from '@/types/admin'
import { apiErrorMessage } from '@/utils/apiError'
import { PromptEvalsPanel } from './PromptEvalsPanel'

const PROVIDERS = [
  { value: 'gemini', label: 'Google Gemini' },
  { value: 'anthropic', label: 'Anthropic Claude' },
  { value: 'openai', label: 'OpenAI GPT' },
]

const PROMPT_LABELS: Record<string, string> = {
  system_prompt: 'System Prompt',
  post_prompt: 'Campaign Post Generation',
  dm_prompt: 'Campaign DM Generation',
  improve_prompt: 'Content Improvement',
  hashtag_prompt: 'Hashtag Generation',
  avatar_prompt: 'AI Avatar / Coach',
}

const PROMPT_VARS: Record<string, string> = {
  post_prompt: '{{targetPlatform}}, {{snippet}}, {{userRole}}, {{requesterTitle}}, {{requesterTeams}}, {{campaignName}}, {{campaignDescription}}, {{campaignPurpose}}, {{product.name}}, {{product.description}}, {{targetIcps}}, {{targetIndustries}}, {{companyInstructions}}, {{userInstructions}}, {{optionalPrompt}}',
  dm_prompt: '{{targetPlatform}}, {{snippet}}, {{userRole}}, {{campaignPurpose}}, {{product.name}}, {{product.description}}, {{companyInstructions}}, {{userInstructions}}, {{optionalPrompt}}',
}

const COMPOSE_CATEGORIES: { value: ComposePromptCategory; label: string }[] = [
  { value: 'thought_leadership', label: 'Thought Leadership' },
  { value: 'storytelling', label: 'Storytelling' },
  { value: 'engagement', label: 'Engagement' },
  { value: 'educational', label: 'Educational' },
  { value: 'product', label: 'Product' },
  { value: 'custom', label: 'Custom' },
]

const COMPOSE_CATEGORY_COLORS: Record<ComposePromptCategory, string> = {
  thought_leadership: 'bg-status-info-subtle text-status-info-text',
  storytelling: 'bg-fill-selected text-text-primary',
  engagement: 'bg-status-positive-subtle text-status-positive-text',
  educational: 'bg-status-warning-subtle text-status-warning-text',
  product: 'bg-status-negative-subtle text-status-negative-text',
  custom: 'bg-surface-muted text-text-primary',
}

// Build the model dropdown options.
//
// Model values come from three sources, in priority order:
//   1. Curated catalog (Ai::ModelCatalog) - the defaults and suggestions.
//      Always shown, and saved without a provider check.
//   2. Live provider /v1/models response - shown so a new release can be
//      picked the day it ships. The backend checks these with the provider on
//      save, so they are flagged as 'checked on save'; a 422 means the
//      provider does not serve the model.
//   3. The currently saved value - included so the form never silently drops
//      a stale config the operator hasn't replaced yet.
function buildModelOptions(
  catalogModels: string[],
  fetchedModels: string[],
  currentModel: string
): { value: string; supported: boolean }[] {
  const seen = new Set<string>()
  const out: { value: string; supported: boolean }[] = []

  for (const m of catalogModels) {
    if (seen.has(m)) continue
    seen.add(m)
    out.push({ value: m, supported: true })
  }
  for (const m of fetchedModels) {
    if (seen.has(m)) continue
    seen.add(m)
    out.push({ value: m, supported: false })
  }
  if (currentModel && !seen.has(currentModel)) {
    out.push({ value: currentModel, supported: false })
  }
  return out
}

// -- Compose Prompt Form Dialog for Superadmin --

function ComposePromptFormDialog({
  open,
  onOpenChange,
  initial,
  onSubmit,
  loading,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
  initial?: ComposePrompt | null
  onSubmit: (data: CreateComposePromptInput) => void
  loading: boolean
}) {
  const [title, setTitle] = useState(initial?.title ?? '')
  const [category, setCategory] = useState<ComposePromptCategory>(
    initial?.category ?? 'custom',
  )
  const [body, setBody] = useState(initial?.body ?? '')
  const [instrs, setInstrs] = useState(initial?.instructions ?? '')

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-lg">
        <DialogHeader>
          <DialogTitle>{initial ? 'Edit System Prompt' : 'Add System Prompt'}</DialogTitle>
        </DialogHeader>
        <div className="space-y-4 py-2">
          <div>
            <Label>Title</Label>
            <Input value={title} onChange={(e) => setTitle(e.target.value)} placeholder="e.g. Industry Hot Take" />
          </div>
          <div>
            <Label>Category</Label>
            <Select value={category} onValueChange={(v) => setCategory(v as ComposePromptCategory)}>
              <SelectTrigger><SelectValue /></SelectTrigger>
              <SelectContent>
                {COMPOSE_CATEGORIES.map((c) => (
                  <SelectItem key={c.value} value={c.value}>{c.label}</SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>
          <div>
            <Label>Body <span className="text-xs text-muted-foreground font-normal">(use {'{{variable}}'} for placeholders)</span></Label>
            <Textarea value={body} onChange={(e) => setBody(e.target.value)} placeholder="Write a {{tone}} post about {{topic}}..." rows={6} className="font-mono text-sm" />
          </div>
          <div>
            <Label>Default Instructions (optional)</Label>
            <Textarea value={instrs} onChange={(e) => setInstrs(e.target.value)} placeholder="Additional context..." rows={3} />
          </div>
        </div>
        <DialogFooter>
          <Button variant="outline" onClick={() => onOpenChange(false)}>Cancel</Button>
          <Button onClick={() => onSubmit({ title, category, body, instructions: instrs || null })} disabled={!title.trim() || !body.trim() || loading}>
            {loading ? 'Saving...' : initial ? 'Update' : 'Create'}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}

// -- Compose Prompts Tab Content --

function ComposePromptsTab() {
  const { data: prompts = [], isLoading } = useAdminComposePrompts()
  const createMut = useCreateAdminComposePrompt()
  const updateMut = useUpdateAdminComposePrompt()
  const deleteMut = useDeleteAdminComposePrompt()
  const [formOpen, setFormOpen] = useState(false)
  const [editing, setEditing] = useState<ComposePrompt | null>(null)

  if (isLoading) return <LoadingSpinner />

  return (
    <div className="space-y-6">
      <div className="flex items-center justify-between">
        <p className="text-sm text-muted-foreground">
          Manage system-wide compose prompts. These appear as templates for all workspaces.
        </p>
        <Button size="sm" onClick={() => { setEditing(null); setFormOpen(true) }}>
          <Plus className="h-4 w-4 mr-1" /> Add System Prompt
        </Button>
      </div>

      {prompts.length === 0 ? (
        <Card>
          <CardContent className="p-8 text-center text-muted-foreground">
            No system compose prompts yet. Create one to get started.
          </CardContent>
        </Card>
      ) : (
        <div className="grid gap-4 md:grid-cols-2 lg:grid-cols-3">
          {prompts.map((prompt) => (
            <Card key={prompt.id}>
              <CardHeader className="pb-2">
                <div className="flex items-center justify-between gap-2">
                  <CardTitle className="text-sm line-clamp-1">{prompt.title}</CardTitle>
                  <Badge variant="secondary" className={`text-xs ${COMPOSE_CATEGORY_COLORS[prompt.category]}`}>
                    {COMPOSE_CATEGORIES.find((c) => c.value === prompt.category)?.label ?? prompt.category}
                  </Badge>
                </div>
              </CardHeader>
              <CardContent className="space-y-2">
                <p className="text-xs text-muted-foreground line-clamp-3 font-mono">{prompt.body}</p>
                {prompt.variables.length > 0 && (
                  <div className="flex flex-wrap gap-1">
                    {prompt.variables.map((v) => (
                      <code key={v} className="text-[10px] bg-muted px-1.5 py-0.5 rounded">{`{{${v}}}`}</code>
                    ))}
                  </div>
                )}
                <div className="flex gap-1 pt-1">
                  <Button variant="ghost" size="sm" onClick={() => { setEditing(prompt); setFormOpen(true) }}>
                    <Pencil className="h-3.5 w-3.5 mr-1" /> Edit
                  </Button>
                  <Button
                    variant="ghost"
                    size="sm"
                    className="text-muted-foreground hover:text-destructive"
                    onClick={() => deleteMut.mutate(prompt.id, {
                      onSuccess: () => toast.success('Prompt deleted'),
                      onError: () => toast.error('Failed to delete'),
                    })}
                  >
                    <Trash2 className="h-3.5 w-3.5 mr-1" /> Delete
                  </Button>
                </div>
              </CardContent>
            </Card>
          ))}
        </div>
      )}

      {formOpen && (
        <ComposePromptFormDialog
          open={formOpen}
          onOpenChange={setFormOpen}
          initial={editing}
          loading={createMut.isPending || updateMut.isPending}
          onSubmit={(data) => {
            if (editing) {
              updateMut.mutate({ promptId: editing.id, data }, {
                onSuccess: () => { toast.success('Prompt updated'); setFormOpen(false) },
                onError: () => toast.error('Failed to update'),
              })
            } else {
              createMut.mutate(data, {
                onSuccess: () => { toast.success('Prompt created'); setFormOpen(false) },
                onError: () => toast.error('Failed to create'),
              })
            }
          }}
        />
      )}
    </div>
  )
}

// -- Main Page --

export default function AIConfigPage() {
  const queryClient = useQueryClient()

  const { data: config, isLoading } = useQuery({
    queryKey: ['admin', 'ai_config'],
    queryFn: () => adminApi.getAIConfig(),
  })

  const { data: promptsData, isLoading: promptsLoading } = useQuery({
    queryKey: ['admin', 'ai_prompts'],
    queryFn: () => adminApi.getAIPrompts(),
  })

  const [primaryProvider, setPrimaryProvider] = useState('')
  const [primaryModel, setPrimaryModel] = useState('')
  const [fallbackProvider, setFallbackProvider] = useState('')
  const [fallbackModel, setFallbackModel] = useState('')
  const [fallbackEnabled, setFallbackEnabled] = useState(false)
  const [rateLimitRpm, setRateLimitRpm] = useState(60)
  const [rateLimitTpm, setRateLimitTpm] = useState(100000)
  const [isDirty, setIsDirty] = useState(false)
  const [testResult, setTestResult] = useState<AITestResult | null>(null)

  const [prompts, setPrompts] = useState<Record<string, string>>({})
  const [promptSources, setPromptSources] = useState<Record<string, string>>({})
  const [posthogConfigured, setPosthogConfigured] = useState(false)
  const [promptsDirty, setPromptsDirty] = useState(false)

  const { data: catalog } = useQuery({
    queryKey: ['admin', 'ai_model_catalog'],
    queryFn: () => adminApi.getAIModelCatalog(),
    staleTime: 60 * 60 * 1000,
  })

  const { data: primaryModels = [], isFetching: primaryModelsFetching } = useQuery({
    queryKey: ['admin', 'ai_models', primaryProvider],
    queryFn: () => adminApi.getAIModels(primaryProvider),
    enabled: !!primaryProvider,
    staleTime: 5 * 60 * 1000,
  })

  const { data: fallbackModels = [], isFetching: fallbackModelsFetching } = useQuery({
    queryKey: ['admin', 'ai_models', fallbackProvider],
    queryFn: () => adminApi.getAIModels(fallbackProvider),
    enabled: !!fallbackProvider,
    staleTime: 5 * 60 * 1000,
  })

  useEffect(() => {
    if (config) {
      setPrimaryProvider(config.primary_provider)
      setPrimaryModel(config.primary_model)
      setFallbackProvider(config.fallback_provider)
      setFallbackModel(config.fallback_model)
      setFallbackEnabled(config.fallback_enabled)
      setRateLimitRpm(config.rate_limit_rpm)
      setRateLimitTpm(config.rate_limit_tpm)
    }
  }, [config])

  useEffect(() => {
    if (promptsData) {
      const values: Record<string, string> = {}
      const sources: Record<string, string> = {}
      for (const [key, entry] of Object.entries(promptsData.prompts)) {
        values[key] = entry.value
        sources[key] = entry.source
      }
      setPrompts(values)
      setPromptSources(sources)
      setPosthogConfigured(promptsData.posthog_configured)
    }
  }, [promptsData])

  const updateMut = useMutation({
    mutationFn: (data: Record<string, unknown>) => adminApi.updateAIConfig(data as Partial<AIConfig>),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'ai_config'] })
      toast.success('AI configuration saved')
      setIsDirty(false)
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'Failed to save configuration')),
  })

  const resetMut = useMutation({
    mutationFn: () => adminApi.resetAIConfig(),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'ai_config'] })
      toast.success('AI configuration reset to defaults')
      setIsDirty(false)
    },
    onError: (error) => toast.error(apiErrorMessage(error, 'Failed to reset configuration')),
  })

  const updatePromptsMut = useMutation({
    mutationFn: (data: Record<string, string>) => adminApi.updateAIPrompts(data),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'ai_prompts'] })
      toast.success('Prompts saved')
      setPromptsDirty(false)
    },
    onError: () => toast.error('Failed to save prompts'),
  })

  const testMut = useMutation({
    mutationFn: () => adminApi.testAIConfig(),
    onSuccess: (data) => {
      setTestResult(data)
      if (data.success) {
        toast.success(`Connection successful (${data.latency_ms}ms)`)
      } else {
        toast.error(`Connection failed: ${data.error}`)
      }
    },
    onError: () => toast.error('Test request failed'),
  })

  const markDirty = () => setIsDirty(true)

  const primaryCatalogModels = catalog?.models[primaryProvider] ?? []
  const fallbackCatalogModels = catalog?.models[fallbackProvider] ?? []
  const primaryModelOptions = buildModelOptions(primaryCatalogModels, primaryModels, primaryModel)
  const fallbackModelOptions = buildModelOptions(fallbackCatalogModels, fallbackModels, fallbackModel)

  if (isLoading || !config) {
    return <div className="flex items-center justify-center h-64"><p className="text-muted-foreground">Loading AI config...</p></div>
  }

  const statusColor = config.status === 'healthy' ? 'bg-status-positive-fill' : config.status === 'not_configured' ? 'bg-icon-secondary' : 'bg-status-negative-fill'

  return (
    <div>
      <div className="flex items-center justify-between mb-6">
        <div className="flex items-center gap-3">
          <h1 className="text-2xl font-bold">AI Configuration</h1>
          <span className={`inline-block h-3 w-3 rounded-full ${statusColor}`} />
          <span className="text-sm text-muted-foreground capitalize">{config.status}</span>
        </div>
        {(isDirty || promptsDirty) && <Badge variant="outline">Unsaved changes</Badge>}
      </div>

      <Tabs defaultValue="providers">
        <TabsList className="mb-6">
          <TabsTrigger value="providers">Providers & Models</TabsTrigger>
          <TabsTrigger value="prompts">Prompts</TabsTrigger>
          <TabsTrigger value="compose_prompts">Compose Prompts</TabsTrigger>
          <TabsTrigger value="writer_evals">Writer evals</TabsTrigger>
          <TabsTrigger value="limits">Rate Limits</TabsTrigger>
        </TabsList>

        <TabsContent value="providers">
          <div className="grid gap-6 md:grid-cols-2 mb-6">
            <Card>
              <CardHeader>
                <CardTitle className="flex items-center justify-between">
                  Primary Provider
                  {config.primary_configured ? (
                    <Badge variant="default" className="flex items-center gap-1"><CheckCircle className="h-3 w-3" /> Connected</Badge>
                  ) : (
                    <Badge variant="destructive" className="flex items-center gap-1"><XCircle className="h-3 w-3" /> Not Configured</Badge>
                  )}
                </CardTitle>
              </CardHeader>
              <CardContent className="space-y-4">
                <div>
                  <Label>Provider</Label>
                  <Select value={primaryProvider} onValueChange={(v) => { setPrimaryProvider(v); setPrimaryModel(''); markDirty() }}>
                    <SelectTrigger><SelectValue /></SelectTrigger>
                    <SelectContent>
                      {PROVIDERS.map((p) => <SelectItem key={p.value} value={p.value}>{p.label}</SelectItem>)}
                    </SelectContent>
                  </Select>
                </div>
                <div>
                  <Label>Model</Label>
                  <Select value={primaryModel} onValueChange={(v) => { setPrimaryModel(v); markDirty() }} disabled={primaryModelsFetching}>
                    <SelectTrigger>
                      {primaryModelsFetching
                        ? <span className="text-muted-foreground text-sm">Loading models...</span>
                        : <SelectValue placeholder="Select a model" />}
                    </SelectTrigger>
                    <SelectContent>
                      {primaryModelOptions.map((m) => (
                        <SelectItem key={m.value} value={m.value}>
                          {m.value}{!m.supported && ' (checked on save)'}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                </div>
                <Button variant="outline" onClick={() => testMut.mutate()} disabled={testMut.isPending} className="w-full">
                  {testMut.isPending ? <><Loader2 className="h-4 w-4 mr-1 animate-spin" /> Testing...</> : 'Test Connection'}
                </Button>
                {testResult && (
                  <div className={`p-3 rounded-lg text-sm ${testResult.success ? 'bg-status-positive-subtle text-status-positive-text border border-status-positive-border' : 'bg-status-negative-subtle text-status-negative-text border border-status-negative-border'}`}>
                    <p className="font-medium">{testResult.success ? 'Success' : 'Failed'} -- {testResult.latency_ms}ms</p>
                    {testResult.response_preview && <p className="mt-1 text-xs">{testResult.response_preview}</p>}
                    {testResult.error && <p className="mt-1 text-xs">{testResult.error}</p>}
                  </div>
                )}
              </CardContent>
            </Card>

            <Card>
              <CardHeader>
                <CardTitle className="flex items-center justify-between">
                  Fallback Provider
                  <div className="flex items-center gap-2">
                    <Label htmlFor="fallback-toggle" className="text-sm font-normal">Enabled</Label>
                    <Switch id="fallback-toggle" checked={fallbackEnabled} onCheckedChange={(v) => { setFallbackEnabled(v); markDirty() }} />
                  </div>
                </CardTitle>
              </CardHeader>
              <CardContent className={`space-y-4 ${!fallbackEnabled ? 'opacity-50 pointer-events-none' : ''}`}>
                <div>
                  <Label>Provider</Label>
                  <Select value={fallbackProvider} onValueChange={(v) => { setFallbackProvider(v); setFallbackModel(''); markDirty() }}>
                    <SelectTrigger><SelectValue /></SelectTrigger>
                    <SelectContent>
                      {PROVIDERS.map((p) => <SelectItem key={p.value} value={p.value}>{p.label}</SelectItem>)}
                    </SelectContent>
                  </Select>
                </div>
                <div>
                  <Label>Model</Label>
                  <Select value={fallbackModel} onValueChange={(v) => { setFallbackModel(v); markDirty() }} disabled={fallbackModelsFetching}>
                    <SelectTrigger>
                      {fallbackModelsFetching
                        ? <span className="text-muted-foreground text-sm">Loading models...</span>
                        : <SelectValue placeholder="Select a model" />}
                    </SelectTrigger>
                    <SelectContent>
                      {fallbackModelOptions.map((m) => (
                        <SelectItem key={m.value} value={m.value}>
                          {m.value}{!m.supported && ' (checked on save)'}
                        </SelectItem>
                      ))}
                    </SelectContent>
                  </Select>
                </div>
                <p className="text-xs text-muted-foreground">Activates automatically when the primary provider fails.</p>
                {config.fallback_configured ? (
                  <Badge variant="default" className="flex items-center gap-1 w-fit"><CheckCircle className="h-3 w-3" /> API Key Set</Badge>
                ) : (
                  <Badge variant="destructive" className="flex items-center gap-1 w-fit"><XCircle className="h-3 w-3" /> Not Configured</Badge>
                )}
              </CardContent>
            </Card>
          </div>

          <div className="flex justify-between items-center">
            <Button
              variant="outline"
              onClick={() => {
                const defaults = [catalog?.models.gemini?.[0], catalog?.models.anthropic?.[0]].filter(Boolean).join(' + ')
                if (window.confirm(`Reset all AI provider/model settings to the application defaults? This clears the saved settings and reverts to ${defaults || 'the default model for each provider'}.`)) {
                  resetMut.mutate()
                }
              }}
              disabled={resetMut.isPending}
            >
              {resetMut.isPending ? 'Resetting...' : 'Reset to Defaults'}
            </Button>
            <Button onClick={() => updateMut.mutate({ primary_provider: primaryProvider, primary_model: primaryModel, fallback_provider: fallbackProvider, fallback_model: fallbackModel, fallback_enabled: fallbackEnabled, rate_limit_rpm: rateLimitRpm, rate_limit_tpm: rateLimitTpm })} disabled={!isDirty || updateMut.isPending} size="lg">
              {updateMut.isPending ? 'Saving...' : 'Save Changes'}
            </Button>
          </div>
        </TabsContent>

        <TabsContent value="writer_evals">
          <PromptEvalsPanel />
        </TabsContent>

        <TabsContent value="prompts">
          {promptsLoading ? (
            <div className="flex items-center justify-center h-40"><p className="text-muted-foreground">Loading prompts...</p></div>
          ) : (
            <div className="space-y-6">
              <p className="text-sm text-muted-foreground">
                Customize the system prompts used for each AI feature. These prompts guide model behavior and tone.
                {posthogConfigured && ' Prompts managed in PostHog take priority over local values.'}
              </p>
              {Object.entries(PROMPT_LABELS).map(([key, label]) => (
                <Card key={key}>
                  <CardHeader className="pb-2">
                    <div className="flex items-center gap-2">
                      <CardTitle className="text-base">{label}</CardTitle>
                      {promptSources[key] === 'posthog' && <Badge variant="default" className="text-xs">PostHog</Badge>}
                      {promptSources[key] === 'custom' && <Badge variant="secondary" className="text-xs">Custom</Badge>}
                      {promptSources[key] === 'default' && <Badge variant="outline" className="text-xs">Default</Badge>}
                    </div>
                    <p className="text-xs text-muted-foreground font-mono">{key}</p>
                    {PROMPT_VARS[key] && (
                      <p className="text-xs text-muted-foreground mt-1">
                        <span className="font-medium">Available variables:</span>{' '}
                        <span className="font-mono">{PROMPT_VARS[key]}</span>
                      </p>
                    )}
                  </CardHeader>
                  <CardContent>
                    <Textarea
                      value={prompts[key] || ''}
                      onChange={(e) => { setPrompts(p => ({ ...p, [key]: e.target.value })); setPromptsDirty(true) }}
                      rows={8}
                      className="font-mono text-sm resize-y"
                      placeholder={`Enter the ${label.toLowerCase()} prompt...`}
                    />
                  </CardContent>
                </Card>
              ))}
              <div className="flex justify-end">
                <Button onClick={() => updatePromptsMut.mutate(prompts)} disabled={!promptsDirty || updatePromptsMut.isPending} size="lg">
                  {updatePromptsMut.isPending ? 'Saving...' : 'Save Prompts'}
                </Button>
              </div>
            </div>
          )}
        </TabsContent>

        <TabsContent value="compose_prompts">
          <ComposePromptsTab />
        </TabsContent>

        <TabsContent value="limits">
          <Card className="mb-6">
            <CardHeader><CardTitle>Rate Limits</CardTitle></CardHeader>
            <CardContent>
              <div className="grid gap-4 md:grid-cols-2">
                <div>
                  <Label>Requests Per Minute (RPM)</Label>
                  <Input type="number" value={rateLimitRpm} onChange={(e) => { setRateLimitRpm(parseInt(e.target.value) || 0); markDirty() }} />
                </div>
                <div>
                  <Label>Tokens Per Minute (TPM)</Label>
                  <Input type="number" value={rateLimitTpm} onChange={(e) => { setRateLimitTpm(parseInt(e.target.value) || 0); markDirty() }} />
                </div>
              </div>
            </CardContent>
          </Card>
          <div className="flex justify-end">
            <Button onClick={() => updateMut.mutate({ rate_limit_rpm: rateLimitRpm, rate_limit_tpm: rateLimitTpm })} disabled={!isDirty || updateMut.isPending} size="lg">
              {updateMut.isPending ? 'Saving...' : 'Save Changes'}
            </Button>
          </div>
        </TabsContent>
      </Tabs>
    </div>
  )
}
