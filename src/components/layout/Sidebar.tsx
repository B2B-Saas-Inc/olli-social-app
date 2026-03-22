import { NavLink, useNavigate } from 'react-router-dom'
import {
  LayoutDashboard, Megaphone, FolderOpen, BarChart3, Calendar,
  PenSquare, FileText, Trophy, Search, Gift, Settings,
  HelpCircle, Zap, Inbox, UserCheck, CreditCard, Share2, Handshake,
  Lock,
} from 'lucide-react'
import { cn } from '@/lib/utils'
import { WorkspaceSwitcher } from './WorkspaceSwitcher'
import { useModuleFlag } from '@/hooks/usePlanFeatures'
import { useRole } from '@/hooks/useRole'

interface NavItem {
  label: string
  icon: React.ComponentType<{ className?: string }>
  path: string
  flag?: string
  adminOnly?: boolean
}

const navItems: NavItem[] = [
  { label: 'Dashboard',     icon: LayoutDashboard, path: 'dashboard' },
  { label: 'Campaigns',     icon: Megaphone,       path: 'campaigns' },
  { label: 'Compose',       icon: PenSquare,       path: 'compose' },
  { label: 'Drafts',        icon: FileText,        path: 'drafts' },
  { label: 'Calendar',      icon: Calendar,        path: 'calendar' },
  { label: 'Library',       icon: FolderOpen,      path: 'library' },
  { label: 'Analytics',     icon: BarChart3,       path: 'analytics',     flag: 'analytics' },
  { label: 'Amplification', icon: Zap,             path: 'amplification', flag: 'amplify' },
  { label: 'Leaderboard',   icon: Trophy,          path: 'leaderboard',   flag: 'leaderboard' },
  { label: 'Prospecting',   icon: Search,          path: 'prospecting',   flag: 'prospecting' },
  { label: 'Inbox',         icon: Inbox,           path: 'inbox',         flag: 'social_inbox' },
  { label: 'Incentives',    icon: Gift,            path: 'incentives',    flag: 'incentives' },
  { label: 'Partnerships',  icon: Handshake,       path: 'partnerships',  flag: 'partnerships' },
  { label: 'Referrals',     icon: Share2,          path: 'referrals',     flag: 'referrals' },
]

const bottomItems: NavItem[] = [
  { label: 'Billing',  icon: CreditCard, path: 'billing',  adminOnly: true },
  { label: 'Settings', icon: Settings,   path: 'settings', adminOnly: true },
  { label: 'Help',     icon: HelpCircle, path: 'help' },
]

function NavItemLink({ item }: { item: NavItem }) {
  const enabled = useModuleFlag(item.flag ?? '__always_enabled__')
  const { isAdmin } = useRole()
  const navigate = useNavigate()

  if (item.adminOnly && !isAdmin) return null

  // Feature-gated items that are disabled: show with a lock icon and
  // redirect to /billing on click instead of hiding entirely.
  if (!enabled) {
    return (
      <li>
        <button
          type="button"
          onClick={() => navigate('/billing')}
          className={cn(
            'flex w-full items-center gap-3 rounded-lg px-3 py-2 text-sm font-medium transition-colors',
            'text-sidebar-foreground/50 hover:bg-sidebar-muted/10 hover:text-sidebar-foreground/70'
          )}
        >
          <item.icon className="h-5 w-5" />
          {item.label}
          <Lock className="ml-auto h-3.5 w-3.5" />
        </button>
      </li>
    )
  }

  return (
    <li>
      <NavLink
        to={`/${item.path}`}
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
  )
}

export function Sidebar() {
  return (
    <aside className="flex h-screen w-64 flex-col bg-sidebar text-sidebar-foreground">
      {/* Logo */}
      <div className="flex h-16 items-center gap-2 px-6">
        <img src="/logo.png" alt="Olli Social" className="h-8 w-auto" />
        <span className="text-xl font-bold text-white">Olli Social</span>
      </div>

      {/* Workspace Switcher */}
      <div className="px-3 pb-2">
        <WorkspaceSwitcher />
      </div>

      {/* Navigation */}
      <nav className="flex-1 overflow-y-auto px-3 py-2">
        <ul className="space-y-1">
          {navItems.map((item) => (
            <NavItemLink key={item.path} item={item} />
          ))}
        </ul>
      </nav>

      {/* Bottom nav */}
      <div className="border-t border-white/10 px-3 py-2">
        <ul className="space-y-1">
          {bottomItems.map((item) => (
            <NavItemLink key={item.path} item={item} />
          ))}
        </ul>
      </div>
    </aside>
  )
}
