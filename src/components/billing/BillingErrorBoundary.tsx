import React from 'react'

interface State { hasError: boolean; error?: Error }

export class BillingErrorBoundary extends React.Component<
  { children: React.ReactNode },
  State
> {
  state: State = { hasError: false }

  static getDerivedStateFromError(error: Error): State {
    return { hasError: true, error }
  }

  render() {
    if (this.state.hasError) {
      return (
        <div className="flex flex-col items-center justify-center p-12 text-center">
          <h2 className="text-xl font-semibold text-gray-900 mb-2">
            Billing temporarily unavailable
          </h2>
          <p className="text-gray-500 mb-6">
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
