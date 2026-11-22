import { Gift, Copy, Users, DollarSign } from 'lucide-react'
import toast from 'react-hot-toast'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useAuthStore } from '@/stores/authStore'
import { PageHeader } from '@/components/shared/PageHeader'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'

export default function ReferralsPage() {
const { workspace } = useWorkspace()
const user = useAuthStore((s) => s.user)
const referralLink = `https://ollisocial.com/ref/${workspace?.slug || 'workspace'}?by=${user?.id || ''}`
const copyLink = () => {
navigator.clipboard.writeText(referralLink)
toast.success('Referral link copied!')
}

return (
<div>
<PageHeader title="Referral Program" description="Invite others and earn rewards" />

  <div className="max-w-2xl space-y-6">  
    {/* Referral Link */}  
    <Card>  
      <CardHeader>  
        <CardTitle className="text-lg flex items-center gap-2">  
          <Gift className="h-5 w-5 text-primary" />  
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
          Share this link with friends and colleagues. When they sign up and subscribe, you both earn rewards.  
        </p>  
      </CardContent>  
    </Card>

    {/* Stats */}  
    <div className="grid gap-4 md:grid-cols-3">  
      <Card>  
        <CardContent className="p-6 text-center">  
          <Users className="h-8 w-8 text-primary mx-auto mb-2" />  
          <p className="text-3xl font-bold">0</p>  
          <p className="text-sm text-muted-foreground">Referrals Sent</p>  
        </CardContent>  
      </Card>  
      <Card>  
        <CardContent className="p-6 text-center">  
          <Users className="h-8 w-8 text-green-500 mx-auto mb-2" />  
          <p className="text-3xl font-bold">0</p>  
          <p className="text-sm text-muted-foreground">Signed Up</p>  
        </CardContent>  
      </Card>  
      <Card>  
        <CardContent className="p-6 text-center">  
          <DollarSign className="h-8 w-8 text-yellow-500 mx-auto mb-2" />  
          <p className="text-3xl font-bold">$0</p>  
          <p className="text-sm text-muted-foreground">Rewards Earned</p>  
        </CardContent>  
      </Card>  
    </div>

    {/* How it works */}  
    <Card>  
      <CardHeader>  
        <CardTitle className="text-lg">How It Works</CardTitle>  
      </CardHeader>  
      <CardContent>  
        <ol className="space-y-3">  
          <li className="flex gap-3">  
            <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full bg-primary text-xs font-bold text-white">1</span>  
            <span className="text-sm">Share your unique referral link with friends and colleagues</span>  
          </li>  
          <li className="flex gap-3">  
            <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full bg-primary text-xs font-bold text-white">2</span>  
            <span className="text-sm">They sign up and create a workspace using your link</span>  
          </li>  
          <li className="flex gap-3">  
            <span className="flex h-6 w-6 shrink-0 items-center justify-center rounded-full bg-primary text-xs font-bold text-white">3</span>  
            <span className="text-sm">When they subscribe to a paid plan, you both get a discount</span>  
          </li>  
        </ol>  
      </CardContent>  
    </Card>  
  </div>  
</div>  
)
}

