import { useEffect } from 'react'
import { HelpCircle, ExternalLink } from 'lucide-react'
import { posthog } from '@/lib/posthog'
import { PageHeader } from '@/components/shared/PageHeader'
import { Card, CardContent } from '@/components/ui/card'
import { Button } from '@/components/ui/button'

export default function SupportPage() {
  const openSupportChat = () => {
    if (posthog?.conversations) {
      posthog.conversations.open()
    }
  }

  return (
    <div>
      <PageHeader title="Support" icon={HelpCircle} />
      <Card className="max-w-lg">
        <CardContent className="flex flex-col items-center gap-4 py-8">
          <HelpCircle className="h-12 w-12 text-muted-foreground" />
          <div className="text-center">
            <h2 className="text-lg font-semibold mb-1">Need help?</h2>
            <p className="text-sm text-muted-foreground">
              Chat with our support team or browse our help center.
            </p>
          </div>
          <Button onClick={openSupportChat} className="gap-2">
            <HelpCircle className="h-4 w-4" /> Open Support Chat
          </Button>
        </CardContent>
      </Card>
    </div>
  )
}
