import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import { Link } from 'react-router-dom'
import { useAuth } from '@/hooks/useAuth'
import { authApi } from '@/api/auth'
import { ResendConfirmation } from '@/components/auth/ResendConfirmation'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Card, CardContent, CardDescription, CardFooter, CardHeader, CardTitle } from '@/components/ui/card'

const loginSchema = z.object({
email: z.string().email('Please enter a valid email'),
password: z.string().min(1, 'Password is required'),
})

type LoginForm = z.infer<typeof loginSchema>

export default function LoginPage() {
const { login, loginLoading, unconfirmedEmail } = useAuth()
const { register, handleSubmit, formState: { errors } } = useForm<LoginForm>({
resolver: zodResolver(loginSchema),
})

const onSubmit = (data: LoginForm) => {
login(data)
}

return (
<div className="flex min-h-screen items-center justify-center bg-background px-4">
<Card className="w-full max-w-md">
<CardHeader className="text-center">
<div className="mx-auto mb-4 flex items-center justify-center gap-2">
<img src="/logo.png" alt="Olli Social" className="h-10 w-auto" />
<span className="text-3xl font-bold text-primary">Olli Social</span>
</div>
<CardTitle className="text-xl">Welcome back</CardTitle>
<CardDescription>Sign in to your account</CardDescription>
</CardHeader>
<CardContent>
{unconfirmedEmail && (
<div className="mb-6 space-y-3 rounded-md border border-border bg-muted p-4">
<div role="alert" className="space-y-1">
<p className="text-sm font-medium">Confirm your email to sign in</p>
<p className="break-words text-sm text-secondary-foreground">
{unconfirmedEmail} isn&apos;t confirmed yet. Open the link we emailed you, or send a new one.
</p>
</div>
<ResendConfirmation key={unconfirmedEmail} email={unconfirmedEmail} />
</div>
)}
<form onSubmit={handleSubmit(onSubmit)} className="space-y-4">
<div className="space-y-2">
<Label htmlFor="email">Email</Label>
<Input
id="email"
type="email"
placeholder="you@company.com"
{...register('email')}
/>
{errors.email && (
<p className="text-sm text-destructive">{errors.email.message}</p>
)}
</div>
<div className="space-y-2">
<div className="flex items-center justify-between">
<Label htmlFor="password">Password</Label>
<Link to="/forgot-password" className="text-xs text-primary hover:underline">
Forgot password?
</Link>
</div>
<Input
id="password"
type="password"
placeholder="Enter your password"
{...register('password')}
/>
{errors.password && (
<p className="text-sm text-destructive">{errors.password.message}</p>
)}
</div>
<Button type="submit" className="w-full" disabled={loginLoading}>
{loginLoading ? 'Signing in...' : 'Sign in'}
</Button>
</form>

      <div className="relative my-6">  
        <div className="absolute inset-0 flex items-center">  
          <div className="w-full border-t border-border" />  
        </div>  
        <div className="relative flex justify-center text-xs uppercase">  
          <span className="bg-surface-raised px-2 text-muted-foreground">Or continue with</span>  
        </div>  
      </div>

      <Button  
        variant="outline"  
        className="w-full"  
        onClick={() => { window.location.href = authApi.googleOAuthUrl() }}  
      >  
        <svg className="mr-2 h-4 w-4" viewBox="0 0 24 24">  
          <path d="M22.56 12.25c0-.78-.07-1.53-.2-2.25H12v4.26h5.92a5.06 5.06 0 0 1-2.2 3.32v2.77h3.57c2.08-1.92 3.28-4.74 3.28-8.1z" fill="#4285F4"/>  
          <path d="M12 23c2.97 0 5.46-.98 7.28-2.66l-3.57-2.77c-.98.66-2.23 1.06-3.71 1.06-2.86 0-5.29-1.93-6.16-4.53H2.18v2.84C3.99 20.53 7.7 23 12 23z" fill="#34A853"/>  
          <path d="M5.84 14.09c-.22-.66-.35-1.36-.35-2.09s.13-1.43.35-2.09V7.07H2.18C1.43 8.55 1 10.22 1 12s.43 3.45 1.18 4.93l2.85-2.22.81-.62z" fill="#FBBC05"/>  
          <path d="M12 5.38c1.62 0 3.06.56 4.21 1.64l3.15-3.15C17.45 2.09 14.97 1 12 1 7.7 1 3.99 3.47 2.18 7.07l3.66 2.84c.87-2.6 3.3-4.53 6.16-4.53z" fill="#EA4335"/>  
        </svg>  
        Continue with Google  
      </Button>  
    </CardContent>  
    <CardFooter className="justify-center">  
      <p className="text-sm text-muted-foreground">  
        Don&apos;t have an account?{' '}  
        <Link to="/signup" className="text-primary hover:underline font-medium">  
          Sign up  
        </Link>  
      </p>  
    </CardFooter>  
  </Card>  
</div>  
)
}

