import { useEffect, useState } from 'react'
import { useSearchParams, Link } from 'react-router-dom'
import { authApi } from '@/api/auth'
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from '@/components/ui/card'
import { CheckCircle, XCircle, Loader2 } from 'lucide-react'

export default function ConfirmEmailPage() {
const [searchParams] = useSearchParams()
const token = searchParams.get('confirmation_token') || ''
const [status, setStatus] = useState<'loading' | 'success' | 'error'>('loading')

useEffect(() => {
if (!token) {
setStatus('error')
return
}
authApi.confirmEmail(token)
.then(() => setStatus('success'))
.catch(() => setStatus('error'))
}, [token])

return (
<div className="flex min-h-screen items-center justify-center bg-background px-4">
<Card className="w-full max-w-md text-center">
<CardHeader>
{status === 'loading' && (
<>
<div className="mx-auto mb-4">
<Loader2 className="h-16 w-16 text-primary animate-spin" />
</div>
<CardTitle>Confirming your email...</CardTitle>
<CardDescription>Please wait while we verify your email address.</CardDescription>
</>
)}
{status === 'success' && (
<>
<div className="mx-auto mb-4">
<CheckCircle className="h-16 w-16 text-green-500" />
</div>
<CardTitle>Email confirmed!</CardTitle>
<CardDescription>Your email has been verified. You can now sign in.</CardDescription>
</>
)}
{status === 'error' && (
<>
<div className="mx-auto mb-4">
<XCircle className="h-16 w-16 text-destructive" />
</div>
<CardTitle>Confirmation failed</CardTitle>
<CardDescription>
The confirmation link is invalid or has expired. Please request a new one.
</CardDescription>
</>
)}
</CardHeader>
<CardFooter className="justify-center">
<Link to="/login" className="text-sm text-primary hover:underline">Go to login</Link>
</CardFooter>
</Card>
</div>
)
}

