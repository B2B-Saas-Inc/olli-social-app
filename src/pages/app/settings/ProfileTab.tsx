import { useState } from 'react'
import { useAuthStore } from '@/stores/authStore'
import { useWorkspace as useAuthWorkspace } from '@/hooks/useWorkspace'
import { useAuth } from '@/hooks/useAuth'
import { Card, CardContent, CardHeader, CardTitle, CardDescription } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Button } from '@/components/ui/button'
import { Textarea } from '@/components/ui/textarea'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { Badge } from '@/components/ui/badge'
import {
  Dialog,
  DialogContent,
  DialogHeader,
  DialogTitle,
  DialogFooter,
} from '@/components/ui/dialog'
import {
  Table,
  TableBody,
  TableCell,
  TableHead,
  TableHeader,
  TableRow,
} from '@/components/ui/table'
import { getInitials } from '@/lib/utils'
import { EnhancedFeatureGate } from '@/components/shared/FeatureGate'
import { WritingSamplesTab } from './WritingSamplesTab'
import { useIsSubscriptionBlocked } from '@/hooks/useSubscriptionBlock'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import { apiKeysApi } from '@/api/apiKeys'
import type { ApiKey, User } from '@/types'

const profileSchema = z.object({
  display_name: z.string().min(1, 'Name is required'),
  job_title: z.string().optional(),
  ai_instructions: z.string().optional(),
})

type ProfileForm = z.infer<typeof profileSchema>

function toForm(user: User | null): Required<ProfileForm> {
  return {
    display_name: user?.display_name || '',
    job_title: user?.job_title || '',
    ai_instructions: user?.ai_instructions || '',
  }
}

export function ProfileTab() {
  const user = useAuthStore((s) => s.user)
  const { updateProfile, updateProfileLoading } = useAuth()
  const isBlocked = useIsSubscriptionBlocked()
  const { register, handleSubmit, getValues, resetField, formState: { errors, dirtyFields } } = useForm<ProfileForm>({
    resolver: zodResolver(profileSchema),
    // The stored user is refreshed from the API while this form is open. A box takes
    // the new value unless it holds an unsaved edit.
    values: toForm(user),
    resetOptions: { keepDirtyValues: true },
  })
  const edited = (Object.keys(profileSchema.shape) as (keyof ProfileForm)[]).filter((name) => dirtyFields[name])

  // An untouched box is not sent: it may be older than the account, and would
  // overwrite what has been saved through the API or MCP since.
  const onSubmit = (data: ProfileForm) => {
    updateProfile(Object.fromEntries(edited.map((name) => [name, data[name]])), {
      onSuccess: (saved) => {
        for (const name of edited) {
          // Anything typed since Save was pressed stays as an unsaved edit
          if (getValues(name) === data[name]) resetField(name, { defaultValue: toForm(saved)[name] })
        }
      },
    })
  }

  return (
    <div className="space-y-6">
      <Card>
        <CardHeader>
          <CardTitle>Profile Information</CardTitle>
        </CardHeader>
        <CardContent className="space-y-4">
          <div className="flex items-center gap-4">
            <Avatar className="h-16 w-16">
              <AvatarImage src={user?.photo_url || undefined} />
              <AvatarFallback className="text-lg">
                {getInitials(user?.display_name || user?.email || '?')}
              </AvatarFallback>
            </Avatar>
            <div>
              <p className="font-medium">{user?.display_name || 'No name set'}</p>
              <p className="text-sm text-muted-foreground">{user?.email}</p>
            </div>
          </div>
          <form onSubmit={handleSubmit(onSubmit)} className="space-y-4">
            <div className="grid gap-4 sm:grid-cols-2">
              <div className="space-y-2">
                <Label>Display Name</Label>
                <Input {...register('display_name')} placeholder="Your name" />
                {errors.display_name && (
                  <p className="text-sm text-destructive">{errors.display_name.message}</p>
                )}
              </div>
              <div className="space-y-2">
                <Label>Email</Label>
                <Input value={user?.email || ''} disabled />
              </div>
              <div className="space-y-2">
                <Label>Job Title</Label>
                <Input {...register('job_title')} maxLength={100} placeholder="e.g. Marketing Manager" />
              </div>
            </div>
            <div className="space-y-2">
              <Label>Personal AI Instructions</Label>
              <Textarea
                {...register('ai_instructions')}
                maxLength={5000}
                placeholder="Tell the AI about your writing style, preferences, or anything it should know about you..."
                rows={4}
              />
              <p className="text-xs text-muted-foreground">
                These instructions help personalize AI-generated content to match your voice and style.
              </p>
            </div>
            <div className="flex justify-end">
              <Button type="submit" disabled={updateProfileLoading || edited.length === 0}>
                {updateProfileLoading ? 'Saving…' : 'Save Changes'}
              </Button>
            </div>
          </form>
        </CardContent>
      </Card>

      <EnhancedFeatureGate feature="api_access" upgradeMessage="API keys require a Team or Custom plan.">
        <ApiKeysCard />
      </EnhancedFeatureGate>

      {/* Writing samples belong to the workspace, so a refused one cannot load them. */}
      {!isBlocked && <WritingSamplesTab />}
    </div>
  )
}

function ApiKeysCard() {
  const workspace = useAuthWorkspace()
  const [newsletter, setNewsletter] = useState(false)
  const queryClient = useQueryClient()
  const [createOpen, setCreateOpen] = useState(false)
  const [newKeyName, setNewKeyName] = useState('')
  const [revealedToken, setRevealedToken] = useState<string | null>(null)
  const [copied, setCopied] = useState(false)

  const { data: keys = [], isLoading } = useQuery({
    queryKey: ['api_keys'],
    queryFn: () => apiKeysApi.list(),
  })

  const createMutation = useMutation({
    mutationFn: (name: string) => apiKeysApi.create(name, newsletter ? workspace.workspaceId : undefined),
    onSuccess: ({ token }) => {
      queryClient.invalidateQueries({ queryKey: ['api_keys'] })
      setRevealedToken(token)
      setNewKeyName('')
    },
  })

  const revokeMutation = useMutation({
    mutationFn: (id: string) => apiKeysApi.revoke(id),
    onSuccess: () => queryClient.invalidateQueries({ queryKey: ['api_keys'] }),
  })

  const handleCreate = () => {
    if (!newKeyName.trim() || (newsletter && !workspace.workspaceId)) return
    createMutation.mutate(newKeyName.trim())
  }

  const handleCopy = () => {
    if (!revealedToken) return
    navigator.clipboard.writeText(revealedToken)
    setCopied(true)
    setTimeout(() => setCopied(false), 2000)
  }

  const handleDialogClose = (open: boolean) => {
    if (!open) {
      setRevealedToken(null)
      setNewKeyName('')
      setCopied(false)
    }
    setCreateOpen(open)
  }

  return (
    <Card>
      <CardHeader className="flex flex-row items-center justify-between">
        <div>
          <CardTitle>API Keys</CardTitle>
          <CardDescription className="mt-1">
            Use these keys to authenticate API requests programmatically.
          </CardDescription>
        </div>
        <Button size="sm" onClick={() => setCreateOpen(true)} disabled={keys.length >= 10}>
          Generate New Key
        </Button>
      </CardHeader>
      <CardContent>
        {isLoading ? (
          <p className="text-sm text-muted-foreground">Loading…</p>
        ) : keys.length === 0 ? (
          <p className="text-sm text-muted-foreground">No API keys yet.</p>
        ) : (
          <Table>
            <TableHeader>
              <TableRow>
                <TableHead>Name</TableHead>
                <TableHead>Key</TableHead>
                <TableHead>Last used</TableHead>
                <TableHead>Created</TableHead>
                <TableHead />
              </TableRow>
            </TableHeader>
            <TableBody>
              {keys.map((key: ApiKey) => (
                <TableRow key={key.id}>
                  <TableCell className="font-medium">{key.name}{key.newsletter_workspace_id && <div className="text-xs text-muted-foreground">Newsletter review only{key.newsletter_workspace_id === workspace.workspaceId ? ' · ' + workspace.workspace?.name : ' · another workspace'}</div>}</TableCell>
                  <TableCell>
                    <code className="text-xs text-muted-foreground">
                      {key.token_prefix}…
                    </code>
                  </TableCell>
                  <TableCell className="text-sm text-muted-foreground">
                    {key.last_used_at
                      ? new Date(key.last_used_at).toLocaleDateString()
                      : <Badge variant="outline">Never</Badge>
                    }
                  </TableCell>
                  <TableCell className="text-sm text-muted-foreground">
                    {new Date(key.created_at).toLocaleDateString()}
                  </TableCell>
                  <TableCell>
                    <Button
                      variant="ghost"
                      size="sm"
                      className="text-destructive hover:text-destructive"
                      onClick={() => revokeMutation.mutate(key.id)}
                      disabled={revokeMutation.isPending}
                    >
                      Revoke
                    </Button>
                  </TableCell>
                </TableRow>
              ))}
            </TableBody>
          </Table>
        )}
      </CardContent>

      <Dialog open={createOpen} onOpenChange={handleDialogClose}>
        <DialogContent>
          <DialogHeader>
            <DialogTitle>
              {revealedToken ? 'Save your API key' : 'Generate API Key'}
            </DialogTitle>
          </DialogHeader>

          {revealedToken ? (
            <div className="space-y-4">
              <p className="text-sm text-muted-foreground">
                Copy this key now — it won&apos;t be shown again.
              </p>
              <div className="flex items-center gap-2">
                <code className="flex-1 rounded bg-muted px-3 py-2 text-xs break-all">
                  {revealedToken}
                </code>
                <Button size="sm" variant="outline" onClick={handleCopy}>
                  {copied ? 'Copied!' : 'Copy'}
                </Button>
              </div>
              <DialogFooter>
                <Button onClick={() => handleDialogClose(false)}>Done</Button>
              </DialogFooter>
            </div>
          ) : (
            <div className="space-y-4">
              <div className="space-y-2">
                <label className="flex items-center gap-2">
                  <input type="checkbox" checked={newsletter} onChange={e => setNewsletter(e.target.checked)} />
                  Newsletter review only for {workspace.workspace?.name} (no publishing)
                </label>
                <Label htmlFor="key-name">Key name</Label>
                <Input
                  id="key-name"
                  placeholder="e.g. CI Pipeline, Local Dev"
                  value={newKeyName}
                  onChange={(e) => setNewKeyName(e.target.value)}
                  onKeyDown={(e) => e.key === 'Enter' && handleCreate()}
                />
              </div>
              <DialogFooter>
                <Button variant="outline" onClick={() => handleDialogClose(false)}>
                  Cancel
                </Button>
                <Button
                  onClick={handleCreate}
                  disabled={!newKeyName.trim() || createMutation.isPending}
                >
                  {createMutation.isPending ? 'Generating…' : 'Generate Key'}
                </Button>
              </DialogFooter>
            </div>
          )}
        </DialogContent>
      </Dialog>
    </Card>
  )
}
