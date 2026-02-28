import { useNavigate } from 'react-router-dom'
import { CreditCard, ExternalLink } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'

export function BillingTab() {
  const { workspace } = useWorkspace()
  const navigate = useNavigate()

  return (
    <Card>
      <CardHeader>
        <CardTitle className="flex items-center gap-2">
          <CreditCard className="h-5 w-5" /> Billing & Subscription
        </CardTitle>
      </CardHeader>
      <CardContent className="space-y-4">
        <div className="flex items-center justify-between">
          <div>
            <p className="text-sm text-muted-foreground">Current plan</p>
            <div className="flex items-center gap-2 mt-1">
              <p className="font-semibold">{workspace?.current_plan_name || 'Free'}</p>
              <Badge variant="secondary">{workspace?.current_plan_name || 'Free'}</Badge>
            </div>
          </div>
          <Button onClick={() => navigate(`/app/${workspace?.slug}/billing`)}>
            <ExternalLink className="mr-2 h-4 w-4" />
            Manage Billing
          </Button>
        </div>
      </CardContent>
    </Card>
  )
}
