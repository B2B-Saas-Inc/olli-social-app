import { NavLink, useParams } from 'react-router-dom'
import {
  LayoutDashboard, Megaphone, FolderOpen, BarChart3, Calendar,
  PenSquare, FileText, Trophy, Search, Gift, Settings,
  Users, HelpCircle, Zap, Inbox, Home, UserCheck, CreditCard,
} from 'lucide-react'
import { cn } from '@/lib/utils'
import { WorkspaceSwitcher } from './WorkspaceSwitcher'

const navItems = [
  { label: 'Home', icon: Home, path: 'home' },
  { label: 'Dashboard', icon: LayoutDashboard, path: 'dashboard' },
  { label: 'Campaigns', icon: Megaphone, path: 'campaigns' },
  { label: 'Compose', icon: PenSquare, path: 'compose' },
  { label: 'Drafts', icon: FileText, path: 'drafts' },
  { label: 'Calendar', icon: Calendar, path: 'calendar' },
  { label: 'Library', icon: FolderOpen, path: 'library' },
  { label: 'Analytics', icon: BarChart3, path: 'analytics' },
  { label: 'Amplification', icon: Zap, path: 'amplification' },
  { label: 'Leaderboard', icon: Trophy, path: 'leaderboard' },
  { label: 'Prospecting', icon: Search, path: 'prospecting' },
  { label: 'Inbox', icon: Inbox, path: 'inbox' },
  { label: 'Incentives', icon: Gift, path: 'incentives' },
  { label: 'Influencer', icon: UserCheck, path: 'influencer' },
  { label: 'Team', icon: Users, path: 'team' },
]

const bottomItems = [
  { label: 'Billing', icon: CreditCard, path: 'billing' },
  { label: 'Settings', icon: Settings, path: 'settings' },
  { label: 'Help', icon: HelpCircle, path: 'help' },
]

export function Sidebar() {
  const { workspaceSlug } = useParams<{ workspaceSlug: string }>()
  const basePath = `/app/${workspaceSlug}`

  return (
    <aside className="flex h-screen w-64 flex-col bg-sidebar text-sidebar-foreground">
      {/* Logo */}
      <div className="flex h-16 items-center px-6">
        <span className="text-xl font-bold text-white">olli.social</span>
      </div>

      {/* Workspace Switcher */}
      <div className="px-3 pb-2">
        <WorkspaceSwitcher />
      </div>

      {/* Navigation */}
      <nav className="flex-1 overflow-y-auto px-3 py-2">
        <ul className="space-y-1">
          {navItems.map((item) => (
            <li key={item.path}>
              <NavLink
                to={`${basePath}/${item.path}`}
                className={({ isActive }) =>
                  cn(
                    'flex items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium transition-colors',
                    isActive
                      ? 'bg-sidebar-active text-white'
                      : 'text-sidebar-foreground hover:bg-sidebar-muted/20 hover:text-white'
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

      {/* Bottom nav */}
      <div className="border-t border-white/10 px-3 py-2">
        <ul className="space-y-1">
          {bottomItems.map((item) => (
            <li key={item.path}>
              <NavLink
                to={`${basePath}/${item.path}`}
                className={({ isActive }) =>
                  cn(
                    'flex items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium transition-colors',
                    isActive
                      ? 'bg-sidebar-active text-white'
                      : 'text-sidebar-foreground hover:bg-sidebar-muted/20 hover:text-white'
                  )
                }
              >
                <item.icon className="h-5 w-5" />
                {item.label}
              </NavLink>
            </li>
          ))}
        </ul>
      </div>
    </aside>
  )
}
