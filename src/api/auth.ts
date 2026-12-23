import { isAxiosError } from 'axios'
import { apiClient, setToken, clearToken } from './client'
import type { SupportIdentity } from '@/lib/supportIdentity'
import type { LoginInput, SignupInput, User } from '@/types'

// Devise's answer to a correct password on an unconfirmed account; a wrong password
// never gets it. Pinned by spec/requests/api/v1/auth/auth_emails_spec.rb.
const UNCONFIRMED_ERROR = 'You have to confirm your email address before continuing.'

export function isUnconfirmedError(error: unknown): boolean {
return isAxiosError(error) && error.response?.data?.error === UNCONFIRMED_ERROR
}

export const authApi = {
async login(data: LoginInput): Promise<User> {
const response = await apiClient.post('/auth/sign_in', {
user: { email: data.email, password: data.password },
})
// JWT is stored by the response interceptor from the Authorization header
const authHeader = response.headers['authorization']
if (authHeader) {
setToken(authHeader.replace('Bearer ', ''))
}
return { id: response.data.data.id, ...response.data.data.attributes }
},

async signup(data: SignupInput): Promise<void> {
await apiClient.post('/auth/sign_up', {
user: {
email: data.email,
password: data.password,
password_confirmation: data.password_confirmation,
display_name: data.display_name,
},
})
},

async logout(): Promise<void> {
try {
await apiClient.delete('/auth/sign_out')
} finally {
clearToken()
}
},

async forgotPassword(email: string): Promise<void> {
await apiClient.post('/auth/password', { user: { email } })
},

async resetPassword(token: string, password: string, passwordConfirmation: string): Promise<void> {
await apiClient.put('/auth/password', {
user: {
reset_password_token: token,
password,
password_confirmation: passwordConfirmation,
},
})
},

async confirmEmail(token: string): Promise<void> {
await apiClient.get('/auth/confirmation', {
params: { confirmation_token: token },
})
},

// The API answers the same way whether or not the address is registered.
async resendConfirmation(email: string): Promise<void> {
await apiClient.post('/auth/confirmation', { user: { email } })
},

async getProfile(): Promise<User> {
const response = await apiClient.get('/profile')
return { id: response.data.data.id, ...response.data.data.attributes }
},

async updateProfile(data: Partial<{ display_name: string; photo_url: string; job_title: string; ai_instructions: string }>): Promise<User> {
const response = await apiClient.put('/profile', { user: data })
return { id: response.data.data.id, ...response.data.data.attributes }
},

// The signed-in user's PostHog Support identity, or null when verification is not
// configured. The support page waits for the answer, so not for long.
async getSupportIdentity(): Promise<SupportIdentity | null> {
const response = await apiClient.get('/profile/support_identity', { timeout: 8000 })
return response.data.data
},

// Google sign-in redirects back with a single-use code, which is traded for the JWT
async exchangeOAuthCode(code: string): Promise<string> {
const response = await apiClient.post('/auth/exchange', { code })
return response.data.data.token
},

googleOAuthUrl(): string {
const baseUrl = import.meta.env.VITE_API_URL || 'http://localhost:3000/v1'
// The API returns here only if it knows the address; otherwise it uses app.ollisocial.com.
const origin = encodeURIComponent(`${window.location.origin}/auth/callback`)
return `${baseUrl}/auth/google_oauth2?origin=${origin}`
},
}

