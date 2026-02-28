import { useState, useCallback } from 'react'
import {
  Sparkles, Copy, RotateCcw,
} from 'lucide-react'
import toast from 'react-hot-toast'
import { useWorkspace } from '@/hooks/useWorkspace'
import { usePostHog } from '@/hooks/usePostHog'
import { useAIUsage } from '@/hooks/useAI'
import { AIAssistPanel } from '@/components/compose/AIAssistPanel'
import { CampaignPanel } from '@/components/compose/CampaignPanel'
import { PageHeader } from '@/components/shared/PageHeader'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Textarea } from '@/components/ui/textarea'
import { Progress } from '@/components/ui/progress'
import {
  Select, SelectContent, SelectItem, SelectTrigger, SelectValue,
} from '@/components/ui/select'
import { Badge } from '@/components/ui/badge'
import { cn } from '@/lib/utils'

const PLATFORMS = [
  { value: 'linkedin', label: 'LinkedIn' },
  { value: 'twitter', label: 'Twitter/X' },
  { value: 'facebook', label: 'Facebook' },
  { value: 'instagram', label: 'Instagram' },
  { value: 'slack', label: 'Slack' },
]

const PLATFORM_LIMITS: Record<string, number> = {
  linkedin: 3000,
  twitter: 280,
  facebook: 5000,
  instagram: 2200,
  slack: 4000,
}

export default function ComposePage() {
  const { workspace } = useWorkspace()
  const { track } = usePostHog()
  const { data: aiUsage } = useAIUsage()

  const [content, setContent] = useState('')
  const [platform, setPlatform] = useState('linkedin')
  const [isAIPanelOpen, setIsAIPanelOpen] = useState(false)

  const handleInsertContent = useCallback(
    (newContent: string) => {
      setContent(newContent)
      track('ai_feature_used', { feature: 'generate_post', platform })
    },
    [track, platform]
  )

  const handleAppendContent = useCallback(
    (appendText: string) => {
      setContent((prev) => prev + appendText)
      track('ai_feature_used', { feature: 'append_content', platform })
    },
    [track, platform]
  )

  const usagePercent = aiUsage
    ? Math.min(
        100,
        Math.round(
          (aiUsage.current_month_tokens / aiUsage.monthly_token_limit) * 100
        )
      )
    : 0

  const characterCount = content.length
  const charLimit = PLATFORM_LIMITS[platform] || 3000
  const isOverLimit = characterCount > charLimit

  const handleCopy = () => {
    navigator.clipboard.writeText(content)
    toast.success('Copied to clipboard')
    track('compose_copied', { platform, length: content.length })
  }

  const handleClear = () => {
    setContent('')
  }

  return (
    <div className="space-y-6">
      <PageHeader
        title="Compose"
        description="Create and refine content with AI assistance"
        action={
          <Button
            variant="outline"
            onClick={() => setIsAIPanelOpen(!isAIPanelOpen)}
          >
            <Sparkles className="h-4 w-4 mr-2" />
            {isAIPanelOpen ? 'Hide AI Assist' : 'AI Assist'}
          </Button>
        }
      />

      <div className="flex gap-6">
        {/* Campaign Panel — fixed left sidebar */}
        <div className="w-72 flex-shrink-0">
          <CampaignPanel platform={platform} onInsert={handleInsertContent} />
        </div>

        {/* Editor + optional AI panel */}
        <div className={cn('flex-1 grid gap-6', isAIPanelOpen ? 'lg:grid-cols-2' : 'grid-cols-1')}>
          {/* Editor */}
          <div className="space-y-4">
            <Card>
              <CardHeader className="pb-3">
                <div className="flex items-center justify-between">
                  <CardTitle className="text-base">Content Editor</CardTitle>
                  <Select value={platform} onValueChange={setPlatform}>
                    <SelectTrigger className="w-36">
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
              </CardHeader>
              <CardContent className="space-y-3">
                <Textarea
                  value={content}
                  onChange={(e) => setContent(e.target.value)}
                  placeholder={`Write your ${platform} post here...`}
                  className="min-h-[250px] resize-none"
                />
                <div className="flex items-center justify-between text-xs">
                  <span className={cn(isOverLimit ? 'text-destructive font-medium' : 'text-muted-foreground')}>
                    {characterCount} / {charLimit} characters
                  </span>
                  <div className="flex items-center gap-2">
                    <Button
                      variant="ghost"
                      size="sm"
                      onClick={handleClear}
                      disabled={!content}
                    >
                      <RotateCcw className="h-3.5 w-3.5 mr-1" />
                      Clear
                    </Button>
                    <Button
                      variant="ghost"
                      size="sm"
                      onClick={handleCopy}
                      disabled={!content}
                    >
                      <Copy className="h-3.5 w-3.5 mr-1" />
                      Copy
                    </Button>
                  </div>
                </div>
              </CardContent>
            </Card>

            {/* AI Usage */}
            {aiUsage && (
              <Card>
                <CardContent className="p-4">
                  <div className="flex items-center justify-between mb-2">
                    <span className="text-sm font-medium">AI Usage This Month</span>
                    <Badge variant="secondary" className="text-xs">
                      {usagePercent}%
                    </Badge>
                  </div>
                  <Progress value={usagePercent} className="h-2" />
                  <p className="text-xs text-muted-foreground mt-1">
                    {aiUsage.current_month_tokens.toLocaleString()} /{' '}
                    {aiUsage.monthly_token_limit.toLocaleString()} tokens
                  </p>
                </CardContent>
              </Card>
            )}
          </div>

          {/* AI Assist Panel */}
          {isAIPanelOpen && (
            <AIAssistPanel
              content={content}
              platform={platform}
              onInsert={handleInsertContent}
              onAppend={handleAppendContent}
            />
          )}
        </div>
      </div>
    </div>
  )
}
