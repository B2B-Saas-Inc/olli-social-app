import { useState, useMemo } from 'react'
import { useGeneratePost } from '@/hooks/useAI'
import toast from 'react-hot-toast'
import { Plus, Pencil, Trash2, Sparkles, Settings2 } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useRole } from '@/hooks/useRole'
import {
  useComposePrompts,
  useCreateComposePrompt,
  useUpdateComposePrompt,
  useDeleteComposePrompt,
} from '@/hooks/useComposePrompts'
import { draftsApi } from '@/api/drafts'
import { apiErrorMessage } from '@/utils/apiError'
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
import {
  Select,
  SelectContent,
  SelectItem,
  SelectTrigger,
  SelectValue,
} from '@/components/ui/select'
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogFooter,
} from '@/components/ui/dialog'
import { Tabs, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'

// ── Constants ──

const CATEGORIES: { value: ComposePromptCategory; label: string }[] = [
  { value: 'thought_leadership', label: 'Thought Leadership' },
  { value: 'storytelling', label: 'Storytelling' },
  { value: 'engagement', label: 'Engagement' },
  { value: 'educational', label: 'Educational' },
  { value: 'product', label: 'Product' },
  { value: 'custom', label: 'Custom' },
]

const CATEGORY_COLORS: Record<ComposePromptCategory, string> = {
  thought_leadership: 'bg-status-info-subtle text-status-info-text',
  storytelling: 'bg-fill-selected text-text-primary',
  engagement: 'bg-status-positive-subtle text-status-positive-text',
  educational: 'bg-status-warning-subtle text-status-warning-text',
  product: 'bg-status-negative-subtle text-status-negative-text',
  custom: 'bg-surface-muted text-text-primary',
}

const VAR_REGEX = /\{\{\s*([^}]+?)\s*\}\}/g

function highlightVariables(body: string): string {
  return body.replace(VAR_REGEX, '[$1]')
}

// ── Prompt Fill Dialog ──

function PromptFillDialog({
  prompt,
  open,
  onOpenChange,
  platform,
  onInsert,
}: {
  prompt: ComposePrompt
  open: boolean
  onOpenChange: (open: boolean) => void
  platform: string
  onInsert: (content: string, draftId?: string) => void
}) {
  const { workspaceId } = useWorkspace()

  const [varValues, setVarValues] = useState<Record<string, string>>({})
  const [instructions, setInstructions] = useState(prompt.instructions || '')
  const [savingIndex, setSavingIndex] = useState<number | null>(null)

  const variables = prompt.variables ?? []

  const resolvedBody = useMemo(() => {
    let text = prompt.body
    for (const v of variables) {
      const re = new RegExp(`\\{\\{\\s*${v.replace(/[.*+?^${}()|[\]\\]/g, '\\$&')}\\s*\\}\\}`, 'g')
      text = text.replace(re, varValues[v] || `{{${v}}}`)
    }
    return text
  }, [prompt.body, variables, varValues])

  const allFilled =
    variables.length === 0 || variables.every((v) => varValues[v]?.trim())

  const generateMutation = useGeneratePost()

  const handleGenerate = () => {
    generateMutation.mutate({
      platform,
      topic: instructions.trim() ? `${resolvedBody}\n\n${instructions.trim()}` : resolvedBody,
      tone: 'professional',
      length: 'medium',
    })
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-lg max-h-[85vh] overflow-y-auto">
        <DialogHeader>
          <DialogTitle>{prompt.title}</DialogTitle>
        </DialogHeader>

        <div className="space-y-4 py-2">
          {/* Prompt body preview */}
          <div className="rounded-lg border bg-muted/50 p-3">
            <p className="text-xs font-medium text-muted-foreground mb-1">
              Prompt Template
            </p>
            <p className="text-sm whitespace-pre-wrap">{highlightVariables(prompt.body)}</p>
          </div>

          {/* Variable inputs */}
          {variables.length > 0 && (
            <div className="space-y-3">
              <p className="text-sm font-medium">Fill in variables</p>
              {variables.map((varName) => (
                <div key={varName}>
                  <Label className="text-xs text-muted-foreground">
                    {`{{${varName}}}`}
                  </Label>
                  <Input
                    value={varValues[varName] ?? ''}
                    onChange={(e) =>
                      setVarValues((prev) => ({
                        ...prev,
                        [varName]: e.target.value,
                      }))
                    }
                    placeholder={varName}
                  />
                </div>
              ))}

              {allFilled && (
                <div className="rounded-lg border border-primary/20 bg-primary/5 p-3">
                  <p className="text-xs font-medium text-primary mb-1">
                    Live Preview
                  </p>
                  <p className="text-sm whitespace-pre-wrap">{resolvedBody}</p>
                </div>
              )}
            </div>
          )}

          {/* Additional instructions */}
          <div>
            <Label>Additional Instructions</Label>
            <Textarea
              value={instructions}
              onChange={(e) => setInstructions(e.target.value)}
              placeholder="Optional: add specific instructions for this generation..."
              rows={3}
            />
          </div>

          {/* Generate button */}
          <Button
            className="w-full"
            onClick={handleGenerate}
            disabled={!allFilled || generateMutation.isPending}
          >
            <Sparkles className="h-4 w-4 mr-2" />
            {generateMutation.isPending ? 'Generating...' : 'Generate'}
          </Button>

          {/* Error */}
          {generateMutation.error && (
            <div className="rounded-md bg-status-negative-subtle p-3">
              <p className="text-sm text-status-negative-text">
                {apiErrorMessage(generateMutation.error, 'Failed to generate. Please try again.')}
              </p>
            </div>
          )}

          {/* Results */}
          {generateMutation.data && (
            <div className="space-y-3">
              <p className="text-xs font-medium text-muted-foreground uppercase">
                Generated Content
              </p>
              <div className="border rounded-lg p-3 space-y-2">
                <p className="text-sm whitespace-pre-wrap">
                  {generateMutation.data.content}
                </p>
                <Button
                  variant="secondary"
                  size="sm"
                  onClick={async () => {
                    setSavingIndex(0)
                    try {
                      const draft = await draftsApi.create(workspaceId, {
                        content: generateMutation.data!.content,
                        platform,
                      })
                      onInsert(generateMutation.data!.content, draft.id)
                      toast.success('Draft saved')
                      onOpenChange(false)
                    } catch {
                      onInsert(generateMutation.data!.content)
                      onOpenChange(false)
                    } finally {
                      setSavingIndex(null)
                    }
                  }}
                  disabled={savingIndex !== null}
                >
                  {savingIndex !== null ? 'Saving...' : 'Use This'}
                </Button>
              </div>
              <p className="text-xs text-muted-foreground">
                Tokens used: {generateMutation.data.tokens_used}
              </p>
            </div>
          )}
        </div>
      </DialogContent>
    </Dialog>
  )
}

// ── Prompt Admin Dialog ──

function PromptFormDialog({
  open,
  onOpenChange,
  initial,
  campaignId,
  onSubmit,
  loading,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
  initial?: ComposePrompt | null
  campaignId?: string | null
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
          <DialogTitle>
            {initial ? 'Edit Prompt' : 'Add Prompt'}
          </DialogTitle>
        </DialogHeader>

        <div className="space-y-4 py-2">
          <div>
            <Label>Title</Label>
            <Input
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              placeholder="e.g. Industry Hot Take"
            />
          </div>
          <div>
            <Label>Category</Label>
            <Select
              value={category}
              onValueChange={(v) => setCategory(v as ComposePromptCategory)}
            >
              <SelectTrigger>
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {CATEGORIES.map((c) => (
                  <SelectItem key={c.value} value={c.value}>
                    {c.label}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>
          <div>
            <Label>
              Body{' '}
              <span className="text-xs text-muted-foreground font-normal">
                (use {'{{variable}}'} for placeholders)
              </span>
            </Label>
            <Textarea
              value={body}
              onChange={(e) => setBody(e.target.value)}
              placeholder="Write a {{tone}} post about {{topic}} for {{audience}}..."
              rows={6}
              className="font-mono text-sm"
            />
          </div>
          <div>
            <Label>Default Instructions (optional)</Label>
            <Textarea
              value={instrs}
              onChange={(e) => setInstrs(e.target.value)}
              placeholder="Additional context for AI generation..."
              rows={3}
            />
          </div>
        </div>

        <DialogFooter>
          <Button variant="outline" onClick={() => onOpenChange(false)}>
            Cancel
          </Button>
          <Button
            onClick={() =>
              onSubmit({
                title,
                category,
                body,
                instructions: instrs || null,
                campaign_id: campaignId ?? undefined,
              })
            }
            disabled={!title.trim() || !body.trim() || loading}
          >
            {loading ? 'Saving...' : initial ? 'Update' : 'Create'}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}

function PromptsAdminDialog({
  open,
  onOpenChange,
  campaignId,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
  campaignId?: string | null
}) {
  const { data: prompts = [], isLoading } = useComposePrompts({
    campaignId: campaignId ?? undefined,
  })
  const createMut = useCreateComposePrompt()
  const updateMut = useUpdateComposePrompt()
  const deleteMut = useDeleteComposePrompt()

  const [formOpen, setFormOpen] = useState(false)
  const [editing, setEditing] = useState<ComposePrompt | null>(null)

  const workspacePrompts = prompts.filter((p) => !p.is_system)

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-2xl max-h-[85vh] overflow-y-auto">
        <DialogHeader>
          <DialogTitle>Manage Prompts</DialogTitle>
        </DialogHeader>

        <div className="space-y-4 py-2">
          <div className="flex justify-end">
            <Button
              size="sm"
              onClick={() => {
                setEditing(null)
                setFormOpen(true)
              }}
            >
              <Plus className="h-4 w-4 mr-1" />
              Add Prompt
            </Button>
          </div>

          {isLoading && <LoadingSpinner />}

          {!isLoading && workspacePrompts.length === 0 && (
            <p className="text-sm text-muted-foreground text-center py-8">
              No workspace prompts yet. Add one to get started.
            </p>
          )}

          <div className="space-y-2">
            {workspacePrompts.map((prompt) => (
              <div
                key={prompt.id}
                className="flex items-start justify-between gap-3 rounded-lg border p-3"
              >
                <div className="min-w-0 flex-1">
                  <div className="flex items-center gap-2">
                    <p className="text-sm font-medium">{prompt.title}</p>
                    <Badge
                      variant="secondary"
                      className={`text-xs ${CATEGORY_COLORS[prompt.category]}`}
                    >
                      {CATEGORIES.find((c) => c.value === prompt.category)
                        ?.label ?? prompt.category}
                    </Badge>
                  </div>
                  <p className="text-xs text-muted-foreground mt-1 line-clamp-2">
                    {prompt.body}
                  </p>
                </div>
                <div className="flex items-center gap-1">
                  <Button
                    variant="ghost"
                    size="icon"
                    className="h-8 w-8"
                    onClick={() => {
                      setEditing(prompt)
                      setFormOpen(true)
                    }}
                  >
                    <Pencil className="h-3.5 w-3.5" />
                  </Button>
                  <Button
                    variant="ghost"
                    size="icon"
                    className="h-8 w-8 text-muted-foreground hover:text-destructive"
                    onClick={() => {
                      deleteMut.mutate(prompt.id, {
                        onSuccess: () => toast.success('Prompt deleted'),
                        onError: () => toast.error('Failed to delete'),
                      })
                    }}
                  >
                    <Trash2 className="h-3.5 w-3.5" />
                  </Button>
                </div>
              </div>
            ))}
          </div>
        </div>
      </DialogContent>

      <PromptFormDialog
        open={formOpen}
        onOpenChange={setFormOpen}
        initial={editing}
        campaignId={campaignId}
        loading={createMut.isPending || updateMut.isPending}
        onSubmit={(data) => {
          if (editing) {
            updateMut.mutate(
              { promptId: editing.id, data },
              {
                onSuccess: () => {
                  toast.success('Prompt updated')
                  setFormOpen(false)
                },
                onError: () => toast.error('Failed to update'),
              },
            )
          } else {
            createMut.mutate(data, {
              onSuccess: () => {
                toast.success('Prompt created')
                setFormOpen(false)
              },
              onError: () => toast.error('Failed to create'),
            })
          }
        }}
      />
    </Dialog>
  )
}

// ── Prompt Card ──

function PromptCard({
  prompt,
  onClick,
}: {
  prompt: ComposePrompt
  onClick: () => void
}) {
  return (
    <Card
      className="flex cursor-pointer flex-col transition-all hover:shadow-md hover:border-primary/40"
      onClick={onClick}
    >
      <CardHeader className="pb-2">
        <CardTitle className="text-sm line-clamp-2">{prompt.title}</CardTitle>
      </CardHeader>
      <CardContent className="flex flex-1 flex-col">
        <p className="text-xs text-muted-foreground line-clamp-3">
          {prompt.body}
        </p>
        {prompt.variables.length > 0 && (
          <div className="flex flex-wrap gap-1 mt-2">
            {prompt.variables.map((v) => (
              <code
                key={v}
                className="text-[10px] bg-muted px-1.5 py-0.5 rounded font-mono"
              >
                {`{{${v}}}`}
              </code>
            ))}
          </div>
        )}
        {/* Pills sit at the foot of the card, level across a row, so they never
            compete with the title (owner feedback, 2026-12-12). */}
        <div className="mt-auto flex flex-wrap items-center gap-2 pt-3">
          <Badge
            variant="secondary"
            className={`text-xs ${CATEGORY_COLORS[prompt.category]}`}
          >
            {CATEGORIES.find((c) => c.value === prompt.category)?.label ??
              prompt.category}
          </Badge>
          {prompt.is_system && (
            <Badge variant="outline" className="text-[10px]">
              System
            </Badge>
          )}
        </div>
      </CardContent>
    </Card>
  )
}

// ── Main Panel ──

interface PromptsPanelProps {
  platform: string
  onInsert: (content: string, draftId?: string) => void
}

export function PromptsPanel({ platform, onInsert }: PromptsPanelProps) {
  const { isAdmin } = useRole()
  const { data: prompts = [], isLoading } = useComposePrompts()
  const [categoryFilter, setCategoryFilter] = useState<string>('all')
  const [selectedPrompt, setSelectedPrompt] = useState<ComposePrompt | null>(
    null,
  )
  const [adminOpen, setAdminOpen] = useState(false)

  const filtered = useMemo(() => {
    if (categoryFilter === 'all') return prompts
    return prompts.filter((p) => p.category === categoryFilter)
  }, [prompts, categoryFilter])

  if (isLoading) return <LoadingSpinner />

  return (
    <div className="space-y-4">
      {/* Toolbar */}
      <div className="flex items-center justify-between gap-3">
        <Tabs
          value={categoryFilter}
          onValueChange={setCategoryFilter}
          className="w-full"
        >
          <TabsList className="h-auto flex-wrap justify-start">
            <TabsTrigger value="all" className="text-xs">
              All
            </TabsTrigger>
            {CATEGORIES.map((c) => (
              <TabsTrigger key={c.value} value={c.value} className="text-xs">
                {c.label}
              </TabsTrigger>
            ))}
          </TabsList>
        </Tabs>

        {isAdmin && (
          <Button
            variant="outline"
            size="sm"
            className="flex-shrink-0"
            onClick={() => setAdminOpen(true)}
          >
            <Settings2 className="h-4 w-4 mr-1" />
            Manage
          </Button>
        )}
      </div>

      {/* Grid */}
      {filtered.length === 0 ? (
        <div className="text-center py-12">
          <p className="text-sm text-muted-foreground">
            {categoryFilter === 'all'
              ? 'No prompts available yet.'
              : 'No prompts in this category.'}
          </p>
        </div>
      ) : (
        <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-3 2xl:grid-cols-4">
          {filtered.map((prompt) => (
            <PromptCard
              key={prompt.id}
              prompt={prompt}
              onClick={() => setSelectedPrompt(prompt)}
            />
          ))}
        </div>
      )}

      {/* Fill dialog */}
      {selectedPrompt && (
        <PromptFillDialog
          prompt={selectedPrompt}
          open
          onOpenChange={(open) => {
            if (!open) setSelectedPrompt(null)
          }}
          platform={platform}
          onInsert={onInsert}
        />
      )}

      {/* Admin dialog */}
      <PromptsAdminDialog
        open={adminOpen}
        onOpenChange={setAdminOpen}
      />
    </div>
  )
}

// Re-export for campaign detail page
export { PromptFormDialog, PromptsAdminDialog, CATEGORIES, CATEGORY_COLORS }
