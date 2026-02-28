import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import { useSearchParams, useNavigate, Link } from 'react-router-dom'
import { useMutation } from '@tanstack/react-query'
import { authApi } from '@/api/auth'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from '@/components/ui/card'
import toast from 'react-hot-toast'

const schema = z.object({
password: z.string().min(8, 'Password must be at least 8 characters'),
password_confirmation: z.string(),
}).refine((d) => d.password === d.password_confirmation, {
message: 'Passwords do not match',
path: ['password_confirmation'],
})

type FormData = z.infer<typeof schema>

export default function ResetPasswordPage() {
const [searchParams] = useSearchParams()
const token = searchParams.get('reset_password_token') || ''
const navigate = useNavigate()
const { register, handleSubmit, formState: { errors } } = useForm<FormData>({
resolver: zodResolver(schema),
})

const mutation = useMutation({
mutationFn: (data: FormData) => authApi.resetPassword(token, data.password, data.password_confirmation),
onSuccess: () => {
toast.success('Password reset successfully! Please sign in.')
navigate('/login')
},
onError: () => toast.error('Failed to reset password. The link may have expired.'),
})

return (
<div className="flex min-h-screen items-center justify-center bg-background px-4">
<Card className="w-full max-w-md">
<CardHeader className="text-center">
<CardTitle className="text-xl">Set new password</CardTitle>
<CardDescription>Enter your new password below</CardDescription>
</CardHeader>
<CardContent>
<form onSubmit={handleSubmit((d) => mutation.mutate(d))} className="space-y-4">
<div className="space-y-2">
<Label htmlFor="password">New Password</Label>
<Input id="password" type="password" placeholder="Min 8 characters" {...register('password')} />
{errors.password && <p className="text-sm text-destructive">{errors.password.message}</p>}
</div>
<div className="space-y-2">
<Label htmlFor="password_confirmation">Confirm Password</Label>
<Input id="password_confirmation" type="password" placeholder="Confirm password" {...register('password_confirmation')} />
{errors.password_confirmation && <p className="text-sm text-destructive">{errors.password_confirmation.message}</p>}
</div>
<Button type="submit" className="w-full" disabled={mutation.isPending}>
{mutation.isPending ? 'Resetting...' : 'Reset password'}
</Button>
</form>
</CardContent>
<CardFooter className="justify-center">
<Link to="/login" className="text-sm text-muted-foreground hover:text-foreground">Back to login</Link>
</CardFooter>
</Card>
</div>
)
}

