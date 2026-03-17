import { useRole } from '../../hooks/useRole';

interface RequireAdminProps {
  children: React.ReactNode;
  fallback?: React.ReactNode;
}

export function RequireAdmin({ children, fallback = null }: RequireAdminProps) {
  const { isAdmin } = useRole();
  if (!isAdmin) return <>{fallback}</>;
  return <>{children}</>;
}
