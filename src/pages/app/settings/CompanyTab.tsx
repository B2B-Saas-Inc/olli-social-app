import { useState, useRef } from 'react'
import { useMutation, useQuery, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { X, Plus, Upload, CheckCircle2, AlertCircle, Copy, RefreshCw } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { workspacesApi } from '@/api/workspaces'
import { apiErrorMessage } from '@/utils/apiError'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { TimeZoneSelect } from '@/components/settings/TimeZoneSelect'
import { Badge } from '@/components/ui/badge'
import { Textarea } from '@/components/ui/textarea'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { RequireAdmin } from '@/components/shared/RequireAdmin'

const INDUSTRIES = [
  'Advertising & Marketing',
  'Consulting',
  'E-commerce & Retail',
  'Education',
  'Finance & Banking',
  'Healthcare',
  'Legal',
  'Manufacturing',
  'Media & Entertainment',
  'Non-profit',
  'Real Estate',
  'SaaS & Technology',
  'Staffing & Recruiting',
  'Travel & Hospitality',
  'Other',
]

const COMPANY_SIZES = [
  { value: '1-10', label: '1–10 employees' },
  { value: '11-50', label: '11–50 employees' },
  { value: '51-200', label: '51–200 employees' },
  { value: '201-500', label: '201–500 employees' },
  { value: '501-1000', label: '501–1,000 employees' },
  { value: '1001+', label: '1,001+ employees' },
]

export function CompanyTab() {
  const { workspace, workspaceId } = useWorkspace()
  const { setCurrentWorkspace } = useWorkspaceStore()
  const queryClient = useQueryClient()

  const [name, setName] = useState(workspace?.name || '')
  const [description, setDescription] = useState(workspace?.description || '')
  const [domain, setDomain] = useState(workspace?.domain || '')
  const [industry, setIndustry] = useState(workspace?.industry || '')
  const [companySize, setCompanySize] = useState(workspace?.company_size || '')
  const [timeZone, setTimeZone] = useState(workspace?.time_zone || 'UTC')

  // Settings state
  const [aiInstructions, setAiInstructions] = useState(workspace?.settings?.ai_instructions || '')
  const [misspellings, setMisspellings] = useState<{ wrong: string; correct: string }[]>(
    workspace?.settings?.common_misspellings || []
  )
  const [blockList, setBlockList] = useState<string[]>(workspace?.settings?.brand_block_list || [])
  const [blockInput, setBlockInput] = useState('')

  // Domain verification
  const domainVerificationQuery = useQuery({
    queryKey: ['domain-verification', workspaceId],
    queryFn: () => workspacesApi.initiateDomainVerification(workspaceId),
    enabled: !!workspaceId && !!workspace?.domain && !workspace?.domain_verified,
    retry: false,
  })

  const checkVerificationMutation = useMutation({
    mutationFn: () => workspacesApi.checkDomainVerification(workspaceId),
    onSuccess: (data) => {
      if (data.verified) {
        toast.success('Domain verified!')
        queryClient.invalidateQueries({ queryKey: ['workspaces'] })
        queryClient.invalidateQueries({ queryKey: ['domain-verification', workspaceId] })
      } else {
        toast.error(data.message || 'TXT record not found yet.')
      }
    },
    onError: () => toast.error('Verification check failed.'),
  })

  const verificationToken = domainVerificationQuery.data?.token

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
    mutationFn: async () => {
      const saved = await workspacesApi.update(workspaceId, {
        name,
        description,
        domain,
        industry: industry || undefined,
        company_size: companySize || undefined,
        time_zone: timeZone,
        settings: {
          ai_instructions: aiInstructions,
          common_misspellings: misspellings.filter((m) => m.wrong.trim()),
          brand_block_list: blockList,
        },
      })
      if (!logoFile) return { updated: saved }
      try {
        return { updated: await workspacesApi.uploadLogo(workspaceId, logoFile) }
      } catch (logoError) {
        // The fields are already stored, so this is not a failed save.
        return { updated: saved, logoError }
      }
    },
    onSuccess: ({ updated, logoError }) => {
      setCurrentWorkspace(updated)
      queryClient.invalidateQueries({ queryKey: ['workspaces'] })
      // Re-sync local state from server response so saved values are reflected
      setName(updated.name || '')
      setDescription(updated.description || '')
      setDomain(updated.domain || '')
      setIndustry(updated.industry || '')
      setCompanySize(updated.company_size || '')
      setTimeZone(updated.time_zone || 'UTC')
      setAiInstructions(updated.settings?.ai_instructions || '')
      setMisspellings(updated.settings?.common_misspellings || [])
      setBlockList(updated.settings?.brand_block_list || [])
      if (logoError) {
        // The chosen file stays selected so that saving again retries it.
        toast.error(`Changes saved, but the logo did not upload: ${apiErrorMessage(logoError, 'please try again.')}`)
        return
      }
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
              {workspace?.domain_verified ? (
                <Badge variant="secondary" className="bg-status-positive-subtle text-status-positive-text shrink-0 gap-1">
                  <CheckCircle2 className="h-3 w-3" /> Verified
                </Badge>
              ) : workspace?.domain ? (
                <Badge variant="outline" className="text-muted-foreground shrink-0">Unverified</Badge>
              ) : null}
            </div>
            <p className="text-xs text-muted-foreground">
              Verify your domain to allow anyone with a matching email address to join this workspace.
            </p>
          </div>
          <div className="space-y-2">
            <Label>Industry</Label>
            <Select value={industry} onValueChange={setIndustry}>
              <SelectTrigger>
                <SelectValue placeholder="Select your industry" />
              </SelectTrigger>
              <SelectContent>
                {INDUSTRIES.map((ind) => (
                  <SelectItem key={ind} value={ind}>{ind}</SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>
          <div className="space-y-2">
            <Label>Company Size</Label>
            <Select value={companySize} onValueChange={setCompanySize}>
              <SelectTrigger>
                <SelectValue placeholder="Select company size" />
              </SelectTrigger>
              <SelectContent>
                {COMPANY_SIZES.map((s) => (
                  <SelectItem key={s.value} value={s.value}>{s.label}</SelectItem>
                ))}
              </SelectContent>
            </Select>
          </div>
          <div className="space-y-2">
            <Label htmlFor="workspace-time-zone">Time zone</Label>
            <TimeZoneSelect id="workspace-time-zone" value={timeZone} onChange={setTimeZone} />
            <p className="text-xs text-muted-foreground">
              Posting windows, goal weeks and streaks follow this time zone.
            </p>
          </div>
          <div className="space-y-2">
            <Label>Slug</Label>
            <Input value={workspace?.slug || ''} disabled />
            <p className="text-xs text-muted-foreground">
              Your workspace URL: app.ollisocial.com
            </p>
          </div>
          <RequireAdmin>
            <Button onClick={() => updateMutation.mutate()} disabled={updateMutation.isPending}>
              {updateMutation.isPending ? 'Saving...' : 'Save Changes'}
            </Button>
          </RequireAdmin>
        </CardContent>
      </Card>

      {/* Domain Verification */}
      {workspace?.domain && !workspace?.domain_verified && (
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center gap-2">
              <AlertCircle className="h-5 w-5 text-status-warning-text" />
              Verify Domain Ownership
            </CardTitle>
          </CardHeader>
          <CardContent className="space-y-4">
            <p className="text-sm text-muted-foreground">
              Add the following DNS TXT record to <strong>{workspace.domain}</strong> to prove ownership.
              Once added, DNS propagation can take up to 48 hours.
            </p>
            {verificationToken ? (
              <div className="space-y-3">
                <div className="rounded-md border bg-muted/50 p-3 space-y-2 font-mono text-sm">
                  <div className="flex justify-between items-center gap-2">
                    <span className="text-muted-foreground text-xs">Type</span>
                    <span>TXT</span>
                  </div>
                  <div className="flex justify-between items-center gap-2">
                    <span className="text-muted-foreground text-xs">Name</span>
                    <span>@</span>
                  </div>
                  <div className="flex items-center justify-between gap-2">
                    <span className="text-muted-foreground text-xs">Value</span>
                    <div className="flex items-center gap-1.5 min-w-0">
                      <span className="truncate">{verificationToken}</span>
                      <button
                        type="button"
                        onClick={() => {
                          navigator.clipboard.writeText(verificationToken)
                          toast.success('Copied!')
                        }}
                        className="shrink-0 text-muted-foreground hover:text-foreground"
                      >
                        <Copy className="h-3.5 w-3.5" />
                      </button>
                    </div>
                  </div>
                </div>
                <Button
                  size="sm"
                  onClick={() => checkVerificationMutation.mutate()}
                  disabled={checkVerificationMutation.isPending}
                >
                  <RefreshCw className={`mr-2 h-3.5 w-3.5 ${checkVerificationMutation.isPending ? 'animate-spin' : ''}`} />
                  {checkVerificationMutation.isPending ? 'Checking...' : 'Check Verification'}
                </Button>
              </div>
            ) : (
              <p className="text-sm text-muted-foreground">Save your domain first to get the verification token.</p>
            )}
          </CardContent>
        </Card>
      )}

      {workspace?.domain && workspace?.domain_verified && (
        <Card className="border-status-positive-border bg-status-positive-subtle/30">
          <CardContent className="p-4 flex items-center gap-3">
            <CheckCircle2 className="h-5 w-5 text-status-positive-text shrink-0" />
            <div>
              <p className="text-sm font-medium text-status-positive-text">Domain verified</p>
              <p className="text-xs text-status-positive-text">
                Anyone with a <strong>@{workspace.domain}</strong> email can request to join this workspace.
              </p>
            </div>
          </CardContent>
        </Card>
      )}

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
          <RequireAdmin>
            <Button onClick={() => updateMutation.mutate()} disabled={updateMutation.isPending} size="sm">
              {updateMutation.isPending ? 'Saving...' : 'Save'}
            </Button>
          </RequireAdmin>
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
          <RequireAdmin>
            <Button onClick={() => updateMutation.mutate()} disabled={updateMutation.isPending} size="sm">
              {updateMutation.isPending ? 'Saving...' : 'Save'}
            </Button>
          </RequireAdmin>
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
          <RequireAdmin>
            <Button onClick={() => updateMutation.mutate()} disabled={updateMutation.isPending} size="sm">
              {updateMutation.isPending ? 'Saving...' : 'Save'}
            </Button>
          </RequireAdmin>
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
            <RequireAdmin>
              <Button variant="destructive" size="sm">Delete Workspace</Button>
            </RequireAdmin>
          </div>
        </CardContent>
      </Card>
    </div>
  )
}
