import { Navigate, useLocation } from 'react-router-dom'
import { useAuthStore } from '@/stores/authStore'
import { rememberLinkedPath } from '@/utils/linkedPath'

interface ProtectedRouteProps {
children: React.ReactNode
}

export function ProtectedRoute({ children }: ProtectedRouteProps) {
const isAuthenticated = useAuthStore((s) => s.isAuthenticated)
const location = useLocation()

if (!isAuthenticated) {
rememberLinkedPath(location)
return <Navigate to="/login" state={{ from: location }} replace />
}

return <>{children}</>
}

