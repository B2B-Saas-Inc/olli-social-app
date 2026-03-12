import { useState } from 'react'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import toast from 'react-hot-toast'
import { HelpCircle, Send, CheckCircle } from 'lucide-react'
import { posthog } from '@/lib/posthog'
import { useAuthStore } from '@/stores/authStore'
import { PageHeader } from '@/components/shared/PageHeader'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Textarea } from '@/components/ui/textarea'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'

const ticketSchema = z.object({
  subject: z.string().min(3, 'Subject is required'),
  description: z.string().min(10, 'Please describe your issue in more detail'),
})

type TicketForm = z.infer<typeof ticketSchema>

export default function SupportPage() {
  const { user } = useAuthStore()
  const [submitted, setSubmitted] = useState(false)
  const [submitting, setSubmitting] = useState(false)
  const [category, setCategory] = useState('general')

  const { register, handleSubmit, formState: { errors }, reset } = useForm<TicketForm>({
    resolver: zodResolver(ticketSchema),
  })

  const onSubmit = async (data: TicketForm) => {
    setSubmitting(true)
    try {
      const message = `**[${category}] ${data.subject}**\n\n${data.description}`

      // Always capture as an event for analytics
      posthog?.capture?.('support_ticket_submitted', {
        subject: data.subject,
        category,
        description: data.description,
      })

      // Also send via Conversations API if available
      try {
        if (posthog?.conversations?.isAvailable?.()) {
          await posthog.conversations.sendMessage(
            message,
            {
              name: user?.display_name || undefined,
              email: user?.email || undefined,
            },
            true // force new ticket
          )
        }
      } catch (convErr) {
        // Conversations API not available — event capture above still tracks it
        console.warn('[Support] Conversations API unavailable:', convErr)
      }

      setSubmitted(true)
      reset()
    } catch (err) {
      toast.error('Failed to submit ticket. Please try again.')
    } finally {
      setSubmitting(false)
    }
  }

  if (submitted) {
    return (
      <div>
        <PageHeader title="Support" icon={HelpCircle} />
        <Card className="max-w-lg">
          <CardContent className="flex flex-col items-center gap-4 py-10">
            <CheckCircle className="h-12 w-12 text-green-500" />
            <div className="text-center">
              <h2 className="text-lg font-semibold mb-1">Ticket submitted</h2>
              <p className="text-sm text-muted-foreground">
                We'll get back to you as soon as possible.
              </p>
            </div>
            <Button variant="outline" onClick={() => setSubmitted(false)}>
              Submit Another Ticket
            </Button>
          </CardContent>
        </Card>
      </div>
    )
  }

  return (
    <div>
      <PageHeader title="Support" icon={HelpCircle} />
      <Card className="max-w-lg">
        <CardHeader>
          <CardTitle>Open a Support Ticket</CardTitle>
        </CardHeader>
        <CardContent>
          <form onSubmit={handleSubmit(onSubmit)} className="space-y-4">
            <div>
              <Label>Category</Label>
              <Select value={category} onValueChange={setCategory}>
                <SelectTrigger className="mt-1">
                  <SelectValue />
                </SelectTrigger>
                <SelectContent>
                  <SelectItem value="general">General</SelectItem>
                  <SelectItem value="bug">Bug Report</SelectItem>
                  <SelectItem value="billing">Billing</SelectItem>
                  <SelectItem value="feature_request">Feature Request</SelectItem>
                  <SelectItem value="integration">Integration Help</SelectItem>
                </SelectContent>
              </Select>
            </div>

            <div>
              <Label>Subject</Label>
              <Input {...register('subject')} placeholder="Brief summary of your issue" className="mt-1" />
              {errors.subject && <p className="text-xs text-destructive mt-1">{errors.subject.message}</p>}
            </div>

            <div>
              <Label>Description</Label>
              <Textarea
                {...register('description')}
                placeholder="Describe your issue in detail. Include steps to reproduce, expected behavior, and any error messages."
                rows={6}
                className="mt-1"
              />
              {errors.description && <p className="text-xs text-destructive mt-1">{errors.description.message}</p>}
            </div>

            <Button type="submit" disabled={submitting} className="w-full">
              {submitting ? 'Submitting...' : <><Send className="h-4 w-4 mr-2" /> Submit Ticket</>}
            </Button>
          </form>
        </CardContent>
      </Card>
    </div>
  )
}
