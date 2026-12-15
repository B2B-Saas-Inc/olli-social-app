import { useState } from 'react'
import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import { Link } from 'react-router-dom'
import { useMutation } from '@tanstack/react-query'
import { authApi } from '@/api/auth'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from '@/components/ui/card'
import { CheckCircle, ArrowLeft } from 'lucide-react'
import toast from 'react-hot-toast'

const schema = z.object({
email: z.string().email('Please enter a valid email'),
})

type FormData = z.infer<typeof schema>

export default function ForgotPasswordPage() {
const [sent, setSent] = useState(false)
const { register, handleSubmit, formState: { errors } } = useForm<FormData>({
resolver: zodResolver(schema),
})

const mutation = useMutation({
mutationFn: (data: FormData) => authApi.forgotPassword(data.email),
onSuccess: () => setSent(true),
onError: () => toast.error('Failed to send reset email. Please try again.'),
})

if (sent) {
return (
<div className="flex min-h-screen items-center justify-center bg-background px-4">
<Card className="w-full max-w-md text-center">
<CardHeader>
<div className="mx-auto mb-4">
<CheckCircle className="h-16 w-16 text-status-positive-text" />
</div>
<CardTitle>Check your email</CardTitle>
<CardDescription>
If an account exists with that email, we sent password reset instructions.
</CardDescription>
</CardHeader>
<CardFooter className="justify-center">
<Link to="/login" className="text-sm text-primary hover:underline">Back to login</Link>
</CardFooter>
</Card>
</div>
)
}

return (
<div className="flex min-h-screen items-center justify-center bg-background px-4">
<Card className="w-full max-w-md">
<CardHeader className="text-center">
<CardTitle className="text-xl">Reset your password</CardTitle>
<CardDescription>Enter your email to receive a reset link</CardDescription>
</CardHeader>
<CardContent>
<form onSubmit={handleSubmit((d) => mutation.mutate(d))} className="space-y-4">
<div className="space-y-2">
<Label htmlFor="email">Email</Label>
<Input id="email" type="email" placeholder="you@company.com" {...register('email')} />
{errors.email && <p className="text-sm text-destructive">{errors.email.message}</p>}
</div>
<Button type="submit" className="w-full" disabled={mutation.isPending}>
{mutation.isPending ? 'Sending...' : 'Send reset link'}
</Button>
</form>
</CardContent>
<CardFooter className="justify-center">
<Link to="/login" className="text-sm text-muted-foreground hover:text-foreground flex items-center gap-1">
<ArrowLeft className="h-4 w-4" /> Back to login
</Link>
</CardFooter>
</Card>
</div>
)
}

