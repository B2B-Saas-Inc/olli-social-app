import { useState, useRef } from 'react'
import { useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { X, Plus, Upload } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { workspacesApi } from '@/api/workspaces'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Badge } from '@/components/ui/badge'
import { Textarea } from '@/components/ui/textarea'

export function CompanyTab() {
  const { workspace, workspaceId } = useWorkspace()
  const { setCurrentWorkspace } = useWorkspaceStore()
  const queryClient = useQueryClient()

  const [name, setName] = useState(workspace?.name || '')
  const [description, setDescription] = useState(workspace?.description || '')
  const [domain, setDomain] = useState(workspace?.domain || '')

  // Settings state
  const [aiInstructions, setAiInstructions] = useState(workspace?.settings?.ai_instructions || '')
  const [misspellings, setMisspellings] = useState<{ wrong: string; correct: string }[]>(
    workspace?.settings?.common_misspellings || []
  )
  const [blockList, setBlockList] = useState<string[]>(workspace?.settings?.brand_block_list || [])
  const [blockInput, setBlockInput] = useState('')

  // Logo state
  const [logoFile, setLogoFile] = useState<File | null>(null)
  const [logoPreview, setLogoPreview] = useState<string | null>(null)
  const fileInputRef = useRef<HTMLInputElement>(null)

  const handleLogoChange = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0]
    if (!file) return
    setLogoFile(file)
    const reader = new FileReader()
    reader.onload = () => setLogoPreview(reader.result as string)
    reader.readAsDataURL(file)
  }

  const updateMutation = useMutation({
    mutationFn: () =>
      workspacesApi.update(
        workspaceId,
        {
          name,
          description,
          domain,
          settings: {
            ai_instructions: aiInstructions,
            common_misspellings: misspellings.filter((m) => m.wrong.trim()),
            brand_block_list: blockList,
          },
        },
        logoFile || undefined
      ),
    onSuccess: (updated) => {
      setCurrentWorkspace(updated)
      queryClient.invalidateQueries({ queryKey: ['workspaces'] })
      setLogoFile(null)
      setLogoPreview(null)
      toast.success('Workspace updated!')
    },
    onError: (err: unknown) => {
      const msg = (err as { response?: { data?: { error?: { message?: string; details?: string[] } } } })
        ?.response?.data?.error
      if (msg?.details?.length) {
        toast.error(msg.details[0]!)
      } else {
        toast.error(msg?.message || 'Failed to update workspace')
      }
    },
  })

  // Misspellings helpers
  const addMisspelling = () => setMisspellings((prev) => [...prev, { wrong: '', correct: '' }])
  const removeMisspelling = (i: number) => setMisspellings((prev) => prev.filter((_, idx) => idx !== i))
  const updateMisspelling = (i: number, field: 'wrong' | 'correct', val: string) =>
    setMisspellings((prev) => prev.map((m, idx) => (idx === i ? { ...m, [field]: val } : m)))

  // Block list helpers
  const addBlockWord = () => {
    const word = blockInput.trim()
    if (word && !blockList.includes(word)) {
      setBlockList((prev) => [...prev, word])
      setBlockInput('')
    }
  }
  const removeBlockWord = (word: string) => setBlockList((prev) => prev.filter((w) => w !== word))

  const displayLogo = logoPreview || workspace?.logo_url

  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <CardTitle>Workspace Settings</CardTitle>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="space-y-2">
            <Label>Workspace Name</Label>
            <Input value={name} onChange={(e) => setName(e.target.value)} placeholder="Workspace name" />
          </div>
          <div className="space-y-2">
            <Label>Description</Label>
            <Input value={description} onChange={(e) => setDescription(e.target.value)} placeholder="What does your team do?" />
          </div>
          <div className="space-y-2">
            <Label>Domain</Label>
            <div className="flex items-center gap-2">
              <Input value={domain} onChange={(e) => setDomain(e.target.value)} placeholder="company.com" />
              {workspace?.domain_verified && (
                <Badge variant="secondary" className="bg-green-100 text-green-700 shrink-0">Verified</Badge>
              )}
            </div>
            <p className="text-xs text-muted-foreground">
              Your company domain is used for automatic team member detection.
            </p>
          </div>
          <div className="space-y-2">
            <Label>Slug</Label>
            <Input value={workspace?.slug || ''} disabled />
            <p className="text-xs text-muted-foreground">
              Your workspace URL: olli.social/app/{workspace?.slug}
            </p>
          </div>
          <Button onClick={() => updateMutation.mutate()} disabled={updateMutation.isPending}>
            {updateMutation.isPending ? 'Saving...' : 'Save Changes'}
          </Button>
        </CardContent>
      </Card>

      {/* Logo Upload */}
      <Card>
        <CardHeader>
          <CardTitle>Logo</CardTitle>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="flex items-center gap-4">
            {displayLogo && (
              <img src={displayLogo} alt="Workspace logo" className="h-16 w-16 rounded object-cover border" />
            )}
            <div>
              <Button
                type="button"
                variant="outline"
                size="sm"
                onClick={() => fileInputRef.current?.click()}
              >
                <Upload className="mr-2 h-4 w-4" />
                {displayLogo ? 'Change Logo' : 'Upload Logo'}
              </Button>
              <input
                ref={fileInputRef}
                type="file"
                accept="image/*"
                className="hidden"
                onChange={handleLogoChange}
              />
              {logoFile && (
                <p className="text-xs text-muted-foreground mt-1">{logoFile.name} — click Save Changes to upload</p>
              )}
            </div>
          </div>
        </CardContent>
      </Card>

      {/* Common Misspellings */}
      <Card>
        <CardHeader>
          <CardTitle>Common Misspellings</CardTitle>
        </CardHeader>
        <CardContent className="space-y-3">
          <p className="text-sm text-muted-foreground">
            Define corrections for common misspellings in AI-generated content.
          </p>
          {misspellings.map((m, i) => (
            <div key={i} className="flex gap-2 items-center">
              <Input
                placeholder="Wrong spelling"
                value={m.wrong}
                onChange={(e) => updateMisspelling(i, 'wrong', e.target.value)}
                className="flex-1"
              />
              <span className="text-muted-foreground">→</span>
              <Input
                placeholder="Correct spelling"
                value={m.correct}
                onChange={(e) => updateMisspelling(i, 'correct', e.target.value)}
                className="flex-1"
              />
              <Button variant="ghost" size="icon" className="h-8 w-8 shrink-0" onClick={() => removeMisspelling(i)}>
                <X className="h-4 w-4" />
              </Button>
            </div>
          ))}
          <Button variant="outline" size="sm" onClick={addMisspelling}>
            <Plus className="mr-2 h-3 w-3" /> Add Misspelling
          </Button>
          <Button onClick={() => updateMutation.mutate()} disabled={updateMutation.isPending} size="sm">
            {updateMutation.isPending ? 'Saving...' : 'Save'}
          </Button>
        </CardContent>
      </Card>

      {/* Brand Block List */}
      <Card>
        <CardHeader>
          <CardTitle>Brand Block List</CardTitle>
        </CardHeader>
        <CardContent className="space-y-3">
          <p className="text-sm text-muted-foreground">
            Words or phrases that should not appear in AI-generated content.
          </p>
          <div className="flex gap-2">
            <Input
              placeholder="Add a word or phrase..."
              value={blockInput}
              onChange={(e) => setBlockInput(e.target.value)}
              onKeyDown={(e) => { if (e.key === 'Enter') { e.preventDefault(); addBlockWord() } }}
              className="flex-1"
            />
            <Button variant="outline" onClick={addBlockWord}>Add</Button>
          </div>
          {blockList.length > 0 && (
            <div className="flex flex-wrap gap-2">
              {blockList.map((word) => (
                <Badge key={word} variant="secondary" className="gap-1">
                  {word}
                  <button onClick={() => removeBlockWord(word)} className="ml-1 hover:text-destructive">
                    <X className="h-3 w-3" />
                  </button>
                </Badge>
              ))}
            </div>
          )}
          <Button onClick={() => updateMutation.mutate()} disabled={updateMutation.isPending} size="sm">
            {updateMutation.isPending ? 'Saving...' : 'Save'}
          </Button>
        </CardContent>
      </Card>

      {/* Company AI Instructions */}
      <Card>
        <CardHeader>
          <CardTitle>Company AI Instructions</CardTitle>
        </CardHeader>
        <CardContent className="space-y-3">
          <p className="text-sm text-muted-foreground">
            Custom instructions for AI content generation across your workspace.
          </p>
          <Textarea
            value={aiInstructions}
            onChange={(e) => setAiInstructions(e.target.value)}
            placeholder="E.g. Always use formal language. Avoid competitor mentions. Focus on enterprise B2B customers..."
            rows={4}
          />
          <Button onClick={() => updateMutation.mutate()} disabled={updateMutation.isPending} size="sm">
            {updateMutation.isPending ? 'Saving...' : 'Save'}
          </Button>
        </CardContent>
      </Card>

      {/* Danger Zone */}
      <Card className="border-destructive/50">
        <CardHeader>
          <CardTitle className="text-destructive">Danger Zone</CardTitle>
        </CardHeader>
        <CardContent>
          <div className="flex items-center justify-between">
            <div>
              <p className="font-medium text-sm">Delete Workspace</p>
              <p className="text-sm text-muted-foreground">This will permanently delete the workspace and all its data.</p>
            </div>
            <Button variant="destructive" size="sm">Delete Workspace</Button>
          </div>
        </CardContent>
      </Card>
    </div>
  )
}
