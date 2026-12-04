import { Component, type ErrorInfo, type ReactNode } from 'react'
import { useLocation } from 'react-router-dom'
import { AlertTriangle } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { captureError } from '@/lib/posthog'
import { isChunkLoadError, shouldClearError } from '@/utils/errorRecovery'

interface Props {
  children: ReactNode
  fallback?: ReactNode
  // A caught error clears when this value changes.
  resetKey?: string
}

interface State {
  hasError: boolean
  error?: Error
}

export class ErrorBoundary extends Component<Props, State> {
  public state: State = { hasError: false }

  public static getDerivedStateFromError(error: Error): State {
    return { hasError: true, error }
  }

  public componentDidCatch(error: Error, errorInfo: ErrorInfo) {
    console.error('Error boundary caught:', error, errorInfo)
    captureError(error, { component_stack: errorInfo.componentStack })
  }

  public componentDidUpdate(prevProps: Props, prevState: State) {
    const clear = shouldClearError(
      { hasError: prevState.hasError, resetKey: prevProps.resetKey },
      { hasError: this.state.hasError, resetKey: this.props.resetKey },
    )
    if (clear) this.reset()
  }

  private reset = () => this.setState({ hasError: false, error: undefined })

  public render() {
    if (!this.state.hasError) return this.props.children
    if (this.props.fallback) return this.props.fallback

    // React.lazy keeps a failed import, so only a page reload can fetch it again.
    const isChunkError = isChunkLoadError(this.state.error)

    return (
      <div role="alert" className="flex flex-col items-center justify-center px-6 py-16 text-center">
        <AlertTriangle className="h-12 w-12 text-destructive mb-4" />
        <h2 className="text-lg font-semibold">
          {isChunkError ? "This page didn't load" : 'Something went wrong'}
        </h2>
        <p className="mt-1 text-sm text-muted-foreground max-w-md">
          {isChunkError
            ? 'Your connection may have dropped, or the app was updated after you opened it. Reload to try again.'
            : this.state.error?.message || 'An unexpected error occurred'}
        </p>
        <Button
          variant="outline"
          className="mt-4"
          onClick={isChunkError ? () => window.location.reload() : this.reset}
        >
          {isChunkError ? 'Reload page' : 'Try again'}
        </Button>
      </div>
    )
  }
}

// Keeps a page's error inside the surrounding layout until the visitor navigates.
export function RouteErrorBoundary({ children }: { children: ReactNode }) {
  const { key } = useLocation()
  return <ErrorBoundary resetKey={key}>{children}</ErrorBoundary>
}
