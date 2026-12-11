import { Copy, Share2 } from 'lucide-react'
import toast from 'react-hot-toast'
import { useWorkspace } from '@/hooks/useWorkspace'
import { buildReferralLink } from '@/utils/referralLink'
import { PageHeader } from '@/components/shared/PageHeader'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'

export default function ReferralsPage() {
const { workspace } = useWorkspace()
const referralLink = buildReferralLink(workspace)
const copyLink = () => {
navigator.clipboard.writeText(referralLink)
toast.success('Referral link copied!')
}

return (
<div>
<PageHeader title="Referrals" description="Invite others to try Olli Social" />

  <div className="max-w-2xl space-y-6">  
    {/* Referral Link */}  
    <Card>  
      <CardHeader>  
        <CardTitle className="text-lg flex items-center gap-2">  
          <Share2 className="h-5 w-5 text-primary" />  
          Your Referral Link  
        </CardTitle>  
      </CardHeader>  
      <CardContent>  
        <div className="flex gap-2">  
          <Input value={referralLink} readOnly className="font-mono text-sm" />  
          <Button onClick={copyLink} variant="outline">  
            <Copy className="mr-2 h-4 w-4" /> Copy  
          </Button>  
        </div>  
        <p className="text-sm text-muted-foreground mt-3">  
          Anyone can use this link to sign up for Olli Social. Sign-ups from it aren&apos;t tracked or rewarded yet.  
        </p>  
      </CardContent>  
    </Card>

    {/* How it works */}  
    <Card>  
      <CardHeader>  
        <CardTitle className="text-lg">How It Works</CardTitle>  
      </CardHeader>  
      <CardContent>  
        <ol className="space-y-3">  
          <li className="flex gap-3">  
            <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full bg-primary text-xs font-bold text-text-on-brand">1</span>  
            <span className="text-sm">Share your referral link</span>  
          </li>  
          <li className="flex gap-3">  
            <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full bg-primary text-xs font-bold text-text-on-brand">2</span>  
            <span className="text-sm">They create an account and set up their own workspace</span>  
          </li>  
        </ol>  
      </CardContent>  
    </Card>  
  </div>  
</div>  
)
}

