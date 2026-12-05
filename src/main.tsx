import React from 'react'
import ReactDOM from 'react-dom/client'
import { BrowserRouter } from 'react-router-dom'
import { QueryClientProvider } from '@tanstack/react-query'
import { ReactQueryDevtools } from '@tanstack/react-query-devtools'
import { Toaster } from 'react-hot-toast'
import { queryClient } from '@/lib/queryClient'
import { initPostHog } from '@/lib/posthog'
import { startSupportIdentity } from '@/lib/supportSignIn'
import { rememberBillingChoice } from '@/utils/billingChoice'
import App from './App'
import '@/index.css'

// Before any redirect drops the query string
rememberBillingChoice(window.location.search)

// Initialize PostHog analytics
initPostHog()
startSupportIdentity()

ReactDOM.createRoot(document.getElementById('root')!).render(
  <React.StrictMode>
    <BrowserRouter>
      <QueryClientProvider client={queryClient}>
        <App />
        <Toaster position="top-right" />
        <ReactQueryDevtools initialIsOpen={false} />
      </QueryClientProvider>
    </BrowserRouter>
  </React.StrictMode>
)
