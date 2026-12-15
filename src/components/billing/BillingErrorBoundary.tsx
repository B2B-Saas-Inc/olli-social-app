import React from 'react'
import { captureError } from '@/lib/posthog'

interface State { hasError: boolean; error?: Error }

export class BillingErrorBoundary extends React.Component<
  { children: React.ReactNode },
  State
> {
  state: State = { hasError: false }

  static getDerivedStateFromError(error: Error): State {
    return { hasError: true, error }
  }

  componentDidCatch(error: Error, errorInfo: React.ErrorInfo) {
    captureError(error, { component_stack: errorInfo.componentStack, area: 'billing' })
  }

  render() {
    if (this.state.hasError) {
      return (
        <div className="flex flex-col items-center justify-center p-12 text-center">
          <h2 className="text-xl font-semibold text-text-primary mb-2">
            Billing temporarily unavailable
          </h2>
          <p className="text-text-secondary mb-6">
            We're having trouble loading your billing information. Please try again.
          </p>
          <button
            onClick={() => {
              this.setState({ hasError: false })
              window.location.reload()
            }}
            className="btn btn-primary"
          >
            Retry
          </button>
        </div>
      )
    }
    return this.props.children
  }
}
