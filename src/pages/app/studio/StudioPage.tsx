import { useCallback, useEffect, useRef, useState } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import toast from 'react-hot-toast'
import {
  AlertTriangle, Copy, FolderOpen, ImagePlus, Loader2, MoreHorizontal, RotateCcw, Sparkles, Trash2, Upload,
} from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useRole } from '@/hooks/useRole'
import { useFeatureEnabled, usePlanFeatures } from '@/hooks/usePlanFeatures'
import { useAuthStore } from '@/stores/authStore'
import {
  useCreateStudioTemplate, useDeleteStudioTemplate, useDuplicateStudioTemplate, useRetryStudioTemplate,
  useStudioTemplates,
} from '@/hooks/useStudio'
import { PageHeader } from '@/components/shared/PageHeader'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { UpgradePrompt } from '@/components/shared/UpgradePrompt'
import { LibraryImagePicker } from '@/components/studio/LibraryImagePicker'
import { Button } from '@/components/ui/button'
import { Card } from '@/components/ui/card'
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'
import { cn, formatRelative } from '@/lib/utils'
import { apiErrorMessage } from '@/utils/apiError'
import type { StudioTemplate } from '@/lib/studio/types'

const ACCEPT = ['image/png', 'image/jpeg', 'image/webp']
const MAX_BYTES = 10 * 1024 * 1024

/** Why a file cannot be read into a template, or null when it can. */
function refusal(file: File): string | null {
  if (!ACCEPT.includes(file.type)) return 'Use a PNG, JPEG or WebP screenshot.'
  if (file.size > MAX_BYTES) return 'That image is over 10 MB. Try a smaller screenshot.'
  return null
}

export default function StudioPage() {
  const { workspaceId, workspaceSlug, workspace } = useWorkspace()
  const { isLoading: planLoading } = usePlanFeatures(workspaceSlug)
  const allowed = useFeatureEnabled(workspaceSlug, 'studio')

  if (planLoading) return <LoadingSpinner />
  if (!allowed) {
    return (
      <div className="mx-auto max-w-3xl">
        <PageHeader title="Studio" description="Turn any social post into a template your team can fill in again and again." />
        <UpgradePrompt
          variant="inline"
          feature="studio"
          currentPlan={workspace?.current_plan_name || 'free'}
          requiredPlan="team"
          message="Studio is part of the Team plan."
        />
      </div>
    )
  }
  return <StudioHome workspaceId={workspaceId} />
}

function StudioHome({ workspaceId }: { workspaceId: string }) {
  const navigate = useNavigate()
  const { isAdmin } = useRole()
  const userId = useAuthStore((s) => s.user?.id)
  const fileInput = useRef<HTMLInputElement>(null)
  const [dragging, setDragging] = useState(false)
  const [progress, setProgress] = useState<number | null>(null)
  const [pickerOpen, setPickerOpen] = useState(false)
  const [deleting, setDeleting] = useState<StudioTemplate | null>(null)

  const templates = useStudioTemplates(workspaceId)
  const create = useCreateStudioTemplate(workspaceId)
  const retry = useRetryStudioTemplate(workspaceId)
  const duplicate = useDuplicateStudioTemplate(workspaceId)
  const remove = useDeleteStudioTemplate(workspaceId)
  const busy = create.isPending

  const upload = useCallback((file: File) => {
    const problem = refusal(file)
    if (problem) {
      toast.error(problem)
      return
    }
    setProgress(0)
    create.mutate({ file, onProgress: setProgress }, {
      onSuccess: () => toast.success('Reading the post. This takes about half a minute.'),
      onError: (error) => toast.error(apiErrorMessage(error, 'The screenshot could not be uploaded.')),
      onSettled: () => setProgress(null),
    })
  }, [create])

  // Paste a screenshot anywhere on the page.
  useEffect(() => {
    function onPaste(event: ClipboardEvent) {
      if (busy) return
      const target = event.target as HTMLElement | null
      if (target?.closest('input, textarea, [contenteditable="true"]')) return
      const file = Array.from(event.clipboardData?.files ?? []).find((f) => f.type.startsWith('image/'))
      if (!file) return
      event.preventDefault()
      upload(file)
    }
    window.addEventListener('paste', onPaste)
    return () => window.removeEventListener('paste', onPaste)
  }, [busy, upload])

  const list = templates.data?.templates ?? []
  const canChange = (t: StudioTemplate) => isAdmin || (!!userId && t.created_by_id === userId)

  return (
    <div>
      <PageHeader
        title="Studio"
        description="Turn any social post into a template your team can fill in again and again."
      />

      <Card
        onDragOver={(e) => {
          e.preventDefault()
          setDragging(true)
        }}
        onDragLeave={() => setDragging(false)}
        onDrop={(e) => {
          e.preventDefault()
          setDragging(false)
          const file = e.dataTransfer.files[0]
          if (file && !busy) upload(file)
        }}
        className={cn(
          'mb-8 flex flex-col items-center gap-4 border-2 border-dashed px-6 py-10 text-center transition-colors',
          dragging ? 'border-primary bg-primary/5' : 'border-border',
        )}
      >
        <div className="flex h-12 w-12 items-center justify-center rounded-full bg-primary/10">
          {busy ? <Loader2 className="h-6 w-6 animate-spin text-primary" /> : <ImagePlus className="h-6 w-6 text-primary" />}
        </div>
        <div>
          <h2 className="text-lg font-semibold">Start from a screenshot</h2>
          <p className="mt-1 max-w-md text-sm text-muted-foreground">
            Drop in a screenshot of any post you like, or paste one with ⌘V. Olli reads its layout, words and colours
            and makes a template you can fill in. Each screenshot uses one AI request.
          </p>
        </div>
        <div className="flex flex-wrap justify-center gap-2">
          <Button onClick={() => fileInput.current?.click()} disabled={busy}>
            <Upload className="mr-2 h-4 w-4" />
            {progress !== null ? `Uploading ${Math.round(progress * 100)}%` : 'Upload screenshot'}
          </Button>
          <Button variant="outline" onClick={() => setPickerOpen(true)} disabled={busy}>
            <FolderOpen className="mr-2 h-4 w-4" />
            Pick from Library
          </Button>
        </div>
        <input
          ref={fileInput}
          type="file"
          accept={ACCEPT.join(',')}
          className="hidden"
          onChange={(e) => {
            const file = e.target.files?.[0]
            e.target.value = ''
            if (file) upload(file)
          }}
        />
      </Card>

      <h2 className="mb-3 text-sm font-semibold uppercase tracking-wide text-muted-foreground">Templates</h2>
      {templates.isLoading ? (
        <LoadingSpinner />
      ) : templates.isError ? (
        <p className="text-sm text-destructive">{apiErrorMessage(templates.error, 'Templates could not be loaded.')}</p>
      ) : list.length === 0 ? (
        <div className="flex flex-col items-center gap-2 rounded-lg border bg-card py-12 text-center">
          <Sparkles className="h-6 w-6 text-muted-foreground" />
          <p className="font-medium">No templates yet</p>
          <p className="max-w-sm text-sm text-muted-foreground">Your first screenshot becomes your first template.</p>
        </div>
      ) : (
        <ul className="grid grid-cols-2 gap-4 sm:grid-cols-3 lg:grid-cols-4">
          {list.map((template) => (
            <li key={template.id}>
              <TemplateCard
                template={template}
                canChange={canChange(template)}
                onOpen={() => navigate(`/studio/${template.id}`)}
                onRetry={() => retry.mutate(template.id, {
                  onError: (error) => toast.error(apiErrorMessage(error, 'The screenshot could not be read again.')),
                })}
                onDuplicate={() => duplicate.mutate(template.id, {
                  onSuccess: () => toast.success('Template copied'),
                  onError: (error) => toast.error(apiErrorMessage(error, 'The template could not be copied.')),
                })}
                onDelete={() => setDeleting(template)}
              />
            </li>
          ))}
        </ul>
      )}

      <LibraryImagePicker
        open={pickerOpen}
        onOpenChange={setPickerOpen}
        title="Pick a screenshot from the Library"
        description="Olli reads the post in the image you pick and makes a template from it."
        onPick={(asset) => {
          create.mutate({ asset }, {
            onSuccess: () => toast.success('Reading the post. This takes about half a minute.'),
            onError: (error) => toast.error(apiErrorMessage(error, 'That image could not be used.')),
          })
        }}
      />

      <ConfirmDialog
        open={!!deleting}
        onOpenChange={(open) => !open && setDeleting(null)}
        title="Delete this template?"
        description="Images already made with it stay in the Library."
        confirmLabel="Delete template"
        loading={remove.isPending}
        onConfirm={() => {
          if (!deleting) return
          remove.mutate(deleting.id, {
            onSuccess: () => {
              toast.success('Template deleted')
              setDeleting(null)
            },
            onError: (error) => toast.error(apiErrorMessage(error, 'The template could not be deleted.')),
          })
        }}
      />
    </div>
  )
}

interface TemplateCardProps {
  template: StudioTemplate
  canChange: boolean
  onOpen: () => void
  onRetry: () => void
  onDuplicate: () => void
  onDelete: () => void
}

function TemplateCard({ template, canChange, onOpen, onRetry, onDuplicate, onDelete }: TemplateCardProps) {
  const preview = template.thumbnail_url || template.source_image_url
  const ready = template.status === 'ready'

  return (
    <Card className="group overflow-hidden">
      <div className="relative">
        {ready ? (
          <Link to={`/studio/${template.id}`} className="block focus:outline-none focus-visible:ring-2 focus-visible:ring-ring">
            <Thumbnail src={preview} />
          </Link>
        ) : (
          <Thumbnail src={template.source_image_url} dimmed />
        )}
        {template.status === 'extracting' && (
          <div className="absolute inset-0 flex flex-col items-center justify-center gap-2 bg-background/70 text-sm font-medium">
            <Loader2 className="h-5 w-5 animate-spin text-primary" />
            Reading the post…
          </div>
        )}
        {template.status === 'failed' && (
          <div className="absolute inset-0 flex flex-col items-center justify-center gap-2 bg-background/85 p-3 text-center text-xs">
            <AlertTriangle className="h-5 w-5 text-status-warning-text" />
            <span>{template.failure_reason || 'Olli could not read this post.'}</span>
            {canChange && (
              <Button size="sm" variant="outline" onClick={onRetry}>
                <RotateCcw className="mr-1 h-3.5 w-3.5" /> Try again
              </Button>
            )}
          </div>
        )}
      </div>
      <div className="flex items-start justify-between gap-2 p-3">
        <button type="button" onClick={ready ? onOpen : undefined} className="min-w-0 text-left" disabled={!ready}>
          <p className="truncate text-sm font-medium">{template.name}</p>
          <p className="truncate text-xs text-muted-foreground">
            {template.renders_count > 0
              ? `Used ${template.renders_count} ${template.renders_count === 1 ? 'time' : 'times'}`
              : `Added ${formatRelative(template.created_at)}`}
          </p>
        </button>
        <DropdownMenu>
          <DropdownMenuTrigger asChild>
            <Button variant="ghost" size="icon" className="h-8 w-8 shrink-0" aria-label={`More for ${template.name}`}>
              <MoreHorizontal className="h-4 w-4" />
            </Button>
          </DropdownMenuTrigger>
          <DropdownMenuContent align="end">
            {ready && (
              <DropdownMenuItem onClick={onDuplicate}>
                <Copy className="mr-2 h-4 w-4" /> Make a copy
              </DropdownMenuItem>
            )}
            {canChange && (
              <DropdownMenuItem onClick={onDelete} className="text-destructive">
                <Trash2 className="mr-2 h-4 w-4" /> Delete
              </DropdownMenuItem>
            )}
            {!ready && !canChange && <DropdownMenuItem disabled>Nothing to do yet</DropdownMenuItem>}
          </DropdownMenuContent>
        </DropdownMenu>
      </div>
    </Card>
  )
}

function Thumbnail({ src, dimmed }: { src: string | null; dimmed?: boolean }) {
  return src ? (
    <img src={src} alt="" loading="lazy" className={cn('aspect-square w-full bg-muted object-cover', dimmed && 'opacity-60')} />
  ) : (
    <div className="flex aspect-square w-full items-center justify-center bg-muted">
      <ImagePlus className="h-6 w-6 text-muted-foreground" />
    </div>
  )
}
