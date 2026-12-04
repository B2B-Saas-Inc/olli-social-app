import { Component, type ErrorInfo, type ReactNode } from 'react'
import { AlertTriangle } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { captureError } from '@/lib/posthog'

interface Props {
children: ReactNode
fallback?: ReactNode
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

public render() {
if (this.state.hasError) {
if (this.props.fallback) return this.props.fallback

  return (  
    <div className="flex flex-col items-center justify-center py-16 text-center">  
      <AlertTriangle className="h-12 w-12 text-destructive mb-4" />  
      <h2 className="text-lg font-semibold">Something went wrong</h2>  
      <p className="mt-1 text-sm text-muted-foreground max-w-md">  
        {this.state.error?.message || 'An unexpected error occurred'}  
      </p>  
      <Button  
        variant="outline"  
        className="mt-4"  
        onClick={() => this.setState({ hasError: false })}  
      >  
        Try again  
      </Button>  
    </div>  
  )  
}

return this.props.children  
}
}

