import { Outlet, NavLink, Link } from 'react-router-dom'
import {
  LayoutDashboard, Building2, Users, Bell,
  Brain, Settings2, Flag, ArrowLeft, CreditCard
} from 'lucide-react'
import { cn } from '@/lib/utils'
import { ImpersonationBanner } from '@/components/shared/ImpersonationBanner'
import { RouteErrorBoundary } from '@/components/shared/ErrorBoundary'

const navItems = [
  { label: 'Dashboard', icon: LayoutDashboard, path: '/superadmin' },
  { label: 'Workspaces', icon: Building2, path: '/superadmin/workspaces' },
  { label: 'Users', icon: Users, path: '/superadmin/users' },
  { label: 'Plans', icon: CreditCard, path: '/superadmin/plans' },
  { label: 'Notifications', icon: Bell, path: '/superadmin/notifications' },
  { label: 'AI Dashboard', icon: Brain, path: '/superadmin/ai-dashboard' },
  { label: 'AI Config', icon: Settings2, path: '/superadmin/ai-config' },
  { label: 'Feature Flags', icon: Flag, path: '/superadmin/feature-flags' },
]

export default function SuperadminLayout() {
  return (
    <div className="flex h-screen overflow-hidden">
      <aside className="flex h-screen w-64 flex-col bg-fill-strong text-text-on-brand">
        <div className="flex h-16 items-center px-6">
          <span className="text-xl font-bold text-text-on-brand">Olli Social</span>
          <span className="ml-2 rounded bg-status-negative-fill px-2 py-0.5 text-xs font-bold text-text-on-brand">ADMIN</span>
        </div>

        <nav className="flex-1 overflow-y-auto px-3 py-2">
          <ul className="space-y-1">
            {navItems.map((item) => (
              <li key={item.path}>
                <NavLink
                  to={item.path}
                  end={item.path === '/superadmin'}
                  className={({ isActive }) =>
                    cn(
                      'flex items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium transition-colors',
                      isActive
                        ? 'bg-fill-strong text-text-on-brand'
                        : 'text-text-tertiary hover:bg-fill-strong hover:text-text-on-brand'
                    )
                  }
                >
                  <item.icon className="h-5 w-5" />
                  {item.label}
                </NavLink>
              </li>
            ))}
          </ul>
        </nav>

        <div className="border-t border-fill-strong px-3 py-3">
          <Link
            to="/app"
            className="flex items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium text-text-tertiary hover:bg-fill-strong hover:text-text-on-brand transition-colors"
          >
            <ArrowLeft className="h-5 w-5" />
            Back to App
          </Link>
        </div>
      </aside>

      <div className="flex flex-1 flex-col overflow-hidden">
        <ImpersonationBanner />
        <header className="flex h-16 items-center border-b border-border bg-surface-raised px-6">
          <h2 className="text-lg font-semibold">Super Admin</h2>
        </header>
        <main className="flex-1 overflow-y-auto bg-background p-6">
          <RouteErrorBoundary>
            <Outlet />
          </RouteErrorBoundary>
        </main>
      </div>
    </div>
  )
}
