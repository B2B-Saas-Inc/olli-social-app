import { useState, useEffect } from 'react'
import { useNavigate } from 'react-router-dom'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import { useMutation, useQuery } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { workspacesApi } from '@/api/workspaces'
import { integrationsApi } from '@/api/integrations'
import { apiErrorMessage } from '@/utils/apiError'
import { useWorkspaceStore } from '@/stores/workspaceStore'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { ArrowRight, ArrowLeft, Building2, Users, Link as LinkIcon, CheckCircle } from 'lucide-react'

const workspaceSchema = z.object({
name: z.string().min(2, 'Workspace name must be at least 2 characters'),
description: z.string().optional(),
})

const inviteSchema = z.object({
emails: z.string().optional(),
})

type WorkspaceForm = z.infer<typeof workspaceSchema>
type InviteForm = z.infer<typeof inviteSchema>

const steps = [
{ title: 'Create Workspace', icon: Building2 },
{ title: 'Invite Team', icon: Users },
{ title: 'Connect LinkedIn', icon: LinkIcon },
{ title: 'All Done', icon: CheckCircle },
]

export default function OnboardingPage() {
const [step, setStep] = useState(0)
const navigate = useNavigate()
const { setCurrentWorkspace, setWorkspaces } = useWorkspaceStore()
const [createdWorkspace, setCreatedWorkspace] = useState<{ id: string; slug: string } | null>(null)

// If the user already has a workspace, skip onboarding entirely
const { data: existingWorkspaces } = useQuery({
  queryKey: ['workspaces'],
  queryFn: () => workspacesApi.list(),
})
useEffect(() => {
  if (existingWorkspaces && existingWorkspaces.workspaces.length > 0) {
    navigate('/', { replace: true })
  }
}, [existingWorkspaces, navigate])

const workspaceForm = useForm<WorkspaceForm>({ resolver: zodResolver(workspaceSchema) })
const inviteForm = useForm<InviteForm>({ resolver: zodResolver(inviteSchema) })

const createWorkspaceMutation = useMutation({
mutationFn: (data: WorkspaceForm) => workspacesApi.create(data),
onSuccess: (workspace) => {
setCreatedWorkspace({ id: workspace.id, slug: workspace.slug })
setCurrentWorkspace(workspace)
setWorkspaces([workspace])
toast.success('Workspace created!')
setStep(1)
},
onError: () => toast.error('Failed to create workspace'),
})

// One at a time, so each invitation sees the seats the last one took. A new
// workspace is on the Free plan, which has no seat to invite anyone into.
const handleInvite = async (data: InviteForm) => {
if (data.emails && createdWorkspace) {
const emailList = data.emails.split(',').map((e) => e.trim()).filter(Boolean)
let sent = 0
let failure: string | null = null
for (const email of emailList) {
try {
await workspacesApi.createInvitation(createdWorkspace.id, { email, role: 'member' })
sent += 1
} catch (error) {
failure = apiErrorMessage(error, 'Failed to send invitation')
}
}
if (sent > 0) toast.success(`Invitations sent to ${sent} ${sent === 1 ? 'person' : 'people'}`)
if (failure) toast.error(failure)
}
setStep(2)
}

const handleConnectLinkedIn = async () => {
if (!createdWorkspace) return
try {
const url = await integrationsApi.linkedin.authorizeUrl(createdWorkspace.id)
window.location.href = url
} catch {
toast.error('Failed to start LinkedIn connection')
}
}

const handleFinish = () => {
navigate('/')
}

return (
<div className="flex min-h-screen items-center justify-center bg-background px-4">
<div className="w-full max-w-lg">
{/* Progress steps */}
<div className="mb-8 flex items-center justify-center gap-2">
{steps.map((s, i) => (
<div key={s.title} className="flex items-center gap-2">
<div className={`flex h-8 w-8 items-center justify-center rounded-full text-sm font-bold ${ i <= step ? 'bg-primary text-text-on-brand' : 'bg-muted text-muted-foreground' }`}>
{i < step ? <CheckCircle className="h-4 w-4" /> : i + 1}
</div>
{i < steps.length - 1 && (
<div className={`h-0.5 w-8 ${i < step ? 'bg-primary' : 'bg-muted'}`} />
)}
</div>
))}
</div>

    {/* Step 0: Create Workspace */}  
    {step === 0 && (  
      <Card>  
        <CardHeader className="text-center">  
          <Building2 className="mx-auto h-12 w-12 text-primary mb-2" />  
          <CardTitle>Create your workspace</CardTitle>  
          <CardDescription>Your workspace is where your team collaborates</CardDescription>  
        </CardHeader>  
        <CardContent>  
          <form onSubmit={workspaceForm.handleSubmit((d) => createWorkspaceMutation.mutate(d))} className="space-y-4">  
            <div className="space-y-2">  
              <Label htmlFor="name">Workspace Name</Label>  
              <Input id="name" placeholder="Acme Inc." {...workspaceForm.register('name')} />  
              {workspaceForm.formState.errors.name && (  
                <p className="text-sm text-destructive">{workspaceForm.formState.errors.name.message}</p>  
              )}  
            </div>  
            <div className="space-y-2">  
              <Label htmlFor="description">Description (optional)</Label>  
              <Input id="description" placeholder="Social media team" {...workspaceForm.register('description')} />  
            </div>  
            <Button type="submit" className="w-full" disabled={createWorkspaceMutation.isPending}>  
              {createWorkspaceMutation.isPending ? 'Creating...' : 'Create Workspace'}  
              <ArrowRight className="ml-2 h-4 w-4" />  
            </Button>  
          </form>  
        </CardContent>  
      </Card>  
    )}

    {/* Step 1: Invite Team */}  
    {step === 1 && (  
      <Card>  
        <CardHeader className="text-center">  
          <Users className="mx-auto h-12 w-12 text-primary mb-2" />  
          <CardTitle>Invite your team</CardTitle>  
          <CardDescription>Add team members to collaborate</CardDescription>  
        </CardHeader>  
        <CardContent>  
          <form onSubmit={inviteForm.handleSubmit(handleInvite)} className="space-y-4">  
            <div className="space-y-2">  
              <Label htmlFor="emails">Email addresses (comma separated)</Label>  
              <Input id="emails" placeholder="jane@company.com, john@company.com" {...inviteForm.register('emails')} />  
            </div>  
            <div className="flex gap-2">  
              <Button type="button" variant="outline" onClick={() => setStep(0)}>  
                <ArrowLeft className="mr-2 h-4 w-4" /> Back  
              </Button>  
              <Button type="submit" className="flex-1">  
                Continue <ArrowRight className="ml-2 h-4 w-4" />  
              </Button>  
            </div>  
            <Button type="button" variant="ghost" className="w-full text-muted-foreground" onClick={() => setStep(2)}>  
              Skip for now  
            </Button>  
          </form>  
        </CardContent>  
      </Card>  
    )}

    {/* Step 2: Connect LinkedIn */}  
    {step === 2 && (  
      <Card>  
        <CardHeader className="text-center">  
          <LinkIcon className="mx-auto h-12 w-12 text-primary mb-2" />  
          <CardTitle>Connect LinkedIn</CardTitle>  
          <CardDescription>Connect your LinkedIn account to start posting and tracking</CardDescription>  
        </CardHeader>  
        <CardContent className="space-y-4">  
          <Button className="w-full" onClick={handleConnectLinkedIn}>  
            Connect LinkedIn  
          </Button>  
          <div className="flex gap-2">  
            <Button variant="outline" onClick={() => setStep(1)}>  
              <ArrowLeft className="mr-2 h-4 w-4" /> Back  
            </Button>  
            <Button variant="ghost" className="flex-1 text-muted-foreground" onClick={() => setStep(3)}>  
              Skip for now  
            </Button>  
          </div>  
        </CardContent>  
      </Card>  
    )}

    {/* Step 3: Done */}  
    {step === 3 && (  
      <Card>  
        <CardHeader className="text-center">  
          <CheckCircle className="mx-auto h-16 w-16 text-status-positive-text mb-2" />  
          <CardTitle>You are all set!</CardTitle>  
          <CardDescription>Your workspace is ready. Start creating campaigns and content.</CardDescription>  
        </CardHeader>  
        <CardContent>  
          <Button className="w-full" onClick={handleFinish}>  
            Go to Dashboard <ArrowRight className="ml-2 h-4 w-4" />  
          </Button>  
        </CardContent>  
      </Card>  
    )}  
  </div>  
</div>  
)
}

