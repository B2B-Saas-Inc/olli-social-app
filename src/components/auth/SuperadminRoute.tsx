import { Navigate } from 'react-router-dom'
import { useAuthStore } from '@/stores/authStore'

interface SuperadminRouteProps {
children: React.ReactNode
}

export function SuperadminRoute({ children }: SuperadminRouteProps) {
const user = useAuthStore((s) => s.user)
const isAuthenticated = useAuthStore((s) => s.isAuthenticated)

if (!isAuthenticated) {
return <Navigate to="/login" replace />
}

if (!user?.superadmin) {
return <Navigate to="/app" replace />
}

return <>{children}</>
}

