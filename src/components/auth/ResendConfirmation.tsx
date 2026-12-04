import { useForm } from 'react-hook-form'
import { zodResolver } from '@hookform/resolvers/zod'
import { z } from 'zod'
import { useMutation } from '@tanstack/react-query'
import { isAxiosError } from 'axios'
import { authApi } from '@/api/auth'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'

const schema = z.object({
  email: z.string().email('Please enter a valid email'),
})

type FormData = z.infer<typeof schema>

// Sends a new confirmation email: to `email` when the page knows it, otherwise to one typed here.
export function ResendConfirmation({ email }: { email?: string }) {
  const { register, handleSubmit, formState: { errors } } = useForm<FormData>({
    resolver: zodResolver(schema),
  })
  const resend = useMutation({ mutationFn: (to: string) => authApi.resendConfirmation(to) })

  // Worded the same whether or not the address is registered
  if (resend.isSuccess) {
    return (
      <div className="space-y-2 text-center">
        <p role="status" className="break-words text-sm">
          If {resend.variables} has an account waiting for confirmation, we sent it a new link. Check your inbox and spam folder.
        </p>
        {!email && (
          <Button type="button" variant="link" size="sm" onClick={() => resend.reset()}>
            Use a different address
          </Button>
        )}
      </div>
    )
  }

  const failure = resend.isError && (
    <p role="alert" className="text-sm text-destructive">
      {isAxiosError(resend.error) && resend.error.response?.status === 429
        ? 'Too many requests. Wait a few minutes, then try again.'
        : "We couldn't send the email. Please try again."}
    </p>
  )
  const label = resend.isPending ? 'Sending...' : 'Send a new confirmation email'

  if (email) {
    return (
      <div className="space-y-2">
        <Button type="button" variant="outline" className="w-full" disabled={resend.isPending} onClick={() => resend.mutate(email)}>
          {label}
        </Button>
        {failure}
      </div>
    )
  }

  return (
    <form onSubmit={handleSubmit((data) => resend.mutate(data.email))} className="space-y-4 text-left" noValidate>
      <div className="space-y-2">
        <Label htmlFor="resend-email">Email</Label>
        <Input id="resend-email" type="email" autoComplete="email" placeholder="you@company.com" {...register('email')} />
        {errors.email && <p className="text-sm text-destructive">{errors.email.message}</p>}
      </div>
      <Button type="submit" className="w-full" disabled={resend.isPending}>
        {label}
      </Button>
      {failure}
    </form>
  )
}
