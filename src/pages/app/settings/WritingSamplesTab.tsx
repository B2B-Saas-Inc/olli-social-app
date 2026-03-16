import { useState } from 'react'
import toast from 'react-hot-toast'
import { Plus, Trash2, FileText } from 'lucide-react'
import {
  useWritingSamples,
  useCreateWritingSample,
  useDeleteWritingSample,
} from '@/hooks/useWritingSamples'
import type { WritingSamplePlatform } from '@/api/writingSamples'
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
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'

const PLATFORMS = [
  { value: 'linkedin', label: 'LinkedIn' },
  { value: 'twitter', label: 'Twitter' },
  { value: 'x', label: 'X' },
  { value: 'other', label: 'Other' },
]

function AddSampleDialog({
  open,
  onOpenChange,
}: {
  open: boolean
  onOpenChange: (open: boolean) => void
}) {
  const createMut = useCreateWritingSample()
  const [title, setTitle] = useState('')
  const [platform, setPlatform] = useState<WritingSamplePlatform>('linkedin')
  const [content, setContent] = useState('')

  const handleSubmit = () => {
    createMut.mutate(
      { title, content, platform },
      {
        onSuccess: () => {
          toast.success('Writing sample added')
          setTitle('')
          setPlatform('linkedin')
          setContent('')
          onOpenChange(false)
        },
        onError: () => toast.error('Failed to add writing sample'),
      },
    )
  }

  return (
    <Dialog open={open} onOpenChange={onOpenChange}>
      <DialogContent className="max-w-lg">
        <DialogHeader>
          <DialogTitle>Add Writing Sample</DialogTitle>
        </DialogHeader>
        <div className="space-y-4 py-2">
          <div>
            <Label>Title</Label>
            <Input
              value={title}
              onChange={(e) => setTitle(e.target.value)}
              placeholder="e.g. LinkedIn Leadership Post"
            />
          </div>
          <div>
            <Label>Platform</Label>
            <Select
              value={platform ?? 'linkedin'}
              onValueChange={(v) => setPlatform(v as WritingSamplePlatform)}
            >
              <SelectTrigger>
                <SelectValue />
              </SelectTrigger>
              <SelectContent>
                {PLATFORMS.map((p) => (
                  <SelectItem key={p.value} value={p.value}>
                    {p.label}
                  </SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>
          <div>
            <Label>Content</Label>
            <Textarea
              value={content}
              onChange={(e) => setContent(e.target.value)}
              placeholder="Paste a writing sample that represents your voice and style..."
              rows={10}
              className="resize-y"
            />
          </div>
        </div>
        <DialogFooter>
          <Button variant="outline" onClick={() => onOpenChange(false)}>
            Cancel
          </Button>
          <Button
            onClick={handleSubmit}
            disabled={!title.trim() || !content.trim() || createMut.isPending}
          >
            {createMut.isPending ? 'Adding...' : 'Add Sample'}
          </Button>
        </DialogFooter>
      </DialogContent>
    </Dialog>
  )
}

export function WritingSamplesTab() {
  const { data: samples = [], isLoading } = useWritingSamples()
  const deleteMut = useDeleteWritingSample()
  const [addOpen, setAddOpen] = useState(false)

  if (isLoading) return <LoadingSpinner />

  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <div className="flex items-center justify-between">
            <div>
              <CardTitle className="text-lg">Writing Samples</CardTitle>
              <p className="text-sm text-muted-foreground mt-1">
                Your writing samples help AI match your voice and tone when
                generating content.
              </p>
            </div>
            <Button size="sm" onClick={() => setAddOpen(true)}>
              <Plus className="h-4 w-4 mr-1" />
              Add Sample
            </Button>
          </div>
        </CardHeader>
        <CardContent>
          {samples.length === 0 ? (
            <div className="text-center py-8">
              <FileText className="h-10 w-10 text-muted-foreground/40 mx-auto mb-3" />
              <p className="text-sm text-muted-foreground">
                No writing samples yet. Add samples of your best content to help
                AI match your style.
              </p>
            </div>
          ) : (
            <div className="space-y-3">
              {samples.map((sample) => (
                <div
                  key={sample.id}
                  className="flex items-start justify-between gap-3 rounded-lg border p-4"
                >
                  <div className="min-w-0 flex-1">
                    <div className="flex items-center gap-2 mb-1">
                      <p className="text-sm font-medium">{sample.title}</p>
                      {sample.platform && (
                        <Badge variant="secondary" className="text-xs">
                          {sample.platform}
                        </Badge>
                      )}
                    </div>
                    <p className="text-xs text-muted-foreground line-clamp-3">
                      {sample.content}
                    </p>
                    <p className="text-[10px] text-muted-foreground mt-2">
                      Added{' '}
                      {new Date(sample.created_at).toLocaleDateString(
                        undefined,
                        { month: 'short', day: 'numeric', year: 'numeric' },
                      )}
                    </p>
                  </div>
                  <Button
                    variant="ghost"
                    size="icon"
                    className="h-8 w-8 text-muted-foreground hover:text-destructive flex-shrink-0"
                    onClick={() =>
                      deleteMut.mutate(sample.id, {
                        onSuccess: () =>
                          toast.success('Writing sample deleted'),
                        onError: () =>
                          toast.error('Failed to delete writing sample'),
                      })
                    }
                  >
                    <Trash2 className="h-3.5 w-3.5" />
                  </Button>
                </div>
              ))}
            </div>
          )}
        </CardContent>
      </Card>

      <AddSampleDialog open={addOpen} onOpenChange={setAddOpen} />
    </div>
  )
}
