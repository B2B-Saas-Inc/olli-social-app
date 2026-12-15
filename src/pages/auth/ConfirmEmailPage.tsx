import { useSearchParams, Link } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { authApi } from '@/api/auth'
import { ResendConfirmation } from '@/components/auth/ResendConfirmation'
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from '@/components/ui/card'
import { CheckCircle, XCircle, Loader2 } from 'lucide-react'

export default function ConfirmEmailPage() {
const [searchParams] = useSearchParams()
const token = searchParams.get('token') || ''

// A query, not an effect: the token works once, and StrictMode runs effects twice
const confirmation = useQuery({
queryKey: ['confirm-email', token],
queryFn: () => authApi.confirmEmail(token).then(() => true),
enabled: !!token,
retry: false,
staleTime: Infinity,
})
const status = !token || confirmation.isError ? 'error' : confirmation.isSuccess ? 'success' : 'loading'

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
<CheckCircle className="h-16 w-16 text-status-positive-text" />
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
This link is invalid or has already been used. If you already confirmed your email, sign in.
If not, send yourself a new link.
</CardDescription>
</>
)}
</CardHeader>
{status === 'error' && (
<CardContent>
<ResendConfirmation />
</CardContent>
)}
<CardFooter className="justify-center">
<Link to="/login" className="text-sm text-primary hover:underline">Go to login</Link>
</CardFooter>
</Card>
</div>
)
}

