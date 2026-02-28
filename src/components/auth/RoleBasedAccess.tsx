import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { useRole } from '@/hooks/useRole'

type WorkspaceRole = 'owner' | 'admin' | 'member' | 'influencer' | 'vip'

interface RoleBasedAccessProps {
  allowedRoles: WorkspaceRole[]
  children: React.ReactNode
  fallback?: React.ReactNode
  resourceName?: string
}

function AccessDeniedMessage({
  currentRole,
  allowedRoles,
  resourceName,
}: {
  currentRole: string
  allowedRoles: WorkspaceRole[]
  resourceName?: string
}) {
  const roleLabel = currentRole.replace(/_/g, ' ').replace(/\b\w/g, (l) => l.toUpperCase())
  const allowedLabel = allowedRoles
    .map((r) => r.replace(/_/g, ' ').replace(/\b\w/g, (l) => l.toUpperCase()))
    .join(', ')

  return (
    <div className="flex flex-col items-center justify-center py-16 text-center">
      <div className="flex h-16 w-16 items-center justify-center rounded-full bg-muted mb-4">
        <svg
          className="h-8 w-8 text-muted-foreground"
          fill="none"
          stroke="currentColor"
          viewBox="0 0 24 24"
        >
          <path
            strokeLinecap="round"
            strokeLinejoin="round"
            strokeWidth={2}
            d="M12 15v2m-6 4h12a2 2 0 002-2v-6a2 2 0 00-2-2H6a2 2 0 00-2 2v6a2 2 0 002 2zm10-10V7a4 4 0 00-8 0v4h8z"
          />
        </svg>
      </div>
      <h3 className="text-lg font-semibold text-foreground">Access Restricted</h3>
      <p className="mt-1 max-w-sm text-sm text-muted-foreground">
        {resourceName
          ? `You don't have permission to access ${resourceName}.`
          : 'You don\'t have permission to access this resource.'}
      </p>
      <p className="mt-2 text-xs text-muted-foreground">
        Your role: <span className="font-medium">{roleLabel}</span>. Required:{' '}
        <span className="font-medium">{allowedLabel}</span>.
      </p>
    </div>
  )
}

export function RoleBasedAccess({
  allowedRoles,
  children,
  fallback,
  resourceName,
}: RoleBasedAccessProps) {
  const { currentRole, isLoading } = useRole()

  if (isLoading) {
    return <LoadingSpinner size="sm" />
  }

  const hasAccess = allowedRoles.includes(currentRole as WorkspaceRole)

  if (!hasAccess) {
    if (fallback !== undefined) {
      return <>{fallback}</>
    }
    return (
      <AccessDeniedMessage
        currentRole={currentRole}
        allowedRoles={allowedRoles}
        resourceName={resourceName}
      />
    )
  }

  return <>{children}</>
}
