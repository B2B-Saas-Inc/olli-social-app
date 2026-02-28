import { useAuthStore } from '@/stores/authStore'
import { useAuth } from '@/hooks/useAuth'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Button } from '@/components/ui/button'
import { Textarea } from '@/components/ui/textarea'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import { getInitials } from '@/lib/utils'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'

const profileSchema = z.object({
  display_name: z.string().min(1, 'Name is required'),
  job_title: z.string().optional(),
  ai_instructions: z.string().optional(),
})

type ProfileForm = z.infer<typeof profileSchema>

export function ProfileTab() {
  const user = useAuthStore((s) => s.user)
  const { updateProfile, updateProfileLoading } = useAuth()
  const { register, handleSubmit, formState: { errors } } = useForm<ProfileForm>({
    resolver: zodResolver(profileSchema),
    defaultValues: {
      display_name: user?.display_name || '',
      job_title: user?.job_title || '',
      ai_instructions: user?.ai_instructions || '',
    },
  })

  const onSubmit = (data: ProfileForm) => {
    updateProfile(data)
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
                <Input defaultValue={user?.email || ''} disabled />
              </div>
              <div className="space-y-2">
                <Label>Job Title</Label>
                <Input {...register('job_title')} placeholder="e.g. Marketing Manager" />
              </div>
            </div>
            <div className="space-y-2">
              <Label>Personal AI Instructions</Label>
              <Textarea
                {...register('ai_instructions')}
                placeholder="Tell the AI about your writing style, preferences, or anything it should know about you..."
                rows={4}
              />
              <p className="text-xs text-muted-foreground">
                These instructions help personalize AI-generated content to match your voice and style.
              </p>
            </div>
            <div className="flex justify-end">
              <Button type="submit" disabled={updateProfileLoading}>
                {updateProfileLoading ? 'Saving…' : 'Save Changes'}
              </Button>
            </div>
          </form>
        </CardContent>
      </Card>
    </div>
  )
}
