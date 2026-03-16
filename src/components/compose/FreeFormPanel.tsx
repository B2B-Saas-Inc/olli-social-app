import { Textarea } from '@/components/ui/textarea'

interface FreeFormPanelProps {
  content: string
  onChange: (content: string) => void
  platform: string
}

export function FreeFormPanel({ content, onChange, platform }: FreeFormPanelProps) {
  return (
    <div className="space-y-3">
      <p className="text-sm text-muted-foreground">
        Write your content directly. Use the AI Assist panel for suggestions.
      </p>
      <Textarea
        value={content}
        onChange={(e) => onChange(e.target.value)}
        placeholder={`Start writing your ${platform} post...`}
        className="min-h-[300px] resize-none text-sm"
      />
    </div>
  )
}
