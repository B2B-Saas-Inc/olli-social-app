import { NavLink, useParams } from 'react-router-dom'
import {
  LayoutDashboard, Megaphone, FolderOpen, BarChart3, Calendar,
  PenSquare, FileText, Trophy, Search, Gift, Settings,
  HelpCircle, Zap, Inbox, Home, UserCheck, CreditCard, Share2,
} from 'lucide-react'
import { cn } from '@/lib/utils'
import { WorkspaceSwitcher } from './WorkspaceSwitcher'
import { useModuleFlag } from '@/hooks/usePlanFeatures'

interface NavItem {
  label: string
  icon: React.ComponentType<{ className?: string }>
  path: string
  flag?: string
}

const navItems: NavItem[] = [
  { label: 'Home',          icon: Home,            path: 'home' },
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
  { label: 'Influencer',    icon: UserCheck,       path: 'influencer',    flag: 'influencers' },
  { label: 'Referrals',     icon: Share2,          path: 'referrals',     flag: 'referrals' },
]

const bottomItems: NavItem[] = [
  { label: 'Billing',  icon: CreditCard, path: 'billing' },
  { label: 'Settings', icon: Settings,   path: 'settings' },
  { label: 'Help',     icon: HelpCircle, path: 'help' },
]

function NavItemLink({ item, basePath }: { item: NavItem; basePath: string }) {
  const enabled = useModuleFlag(item.flag ?? '__always_enabled__')
  if (!enabled) return null

  return (
    <li>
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
  )
}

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
            <NavItemLink key={item.path} item={item} basePath={basePath} />
          ))}
        </ul>
      </nav>

      {/* Bottom nav */}
      <div className="border-t border-white/10 px-3 py-2">
        <ul className="space-y-1">
          {bottomItems.map((item) => (
            <NavItemLink key={item.path} item={item} basePath={basePath} />
          ))}
        </ul>
      </div>
    </aside>
  )
}
