import type { ComponentType, ReactNode } from 'react'
import { Link, NavLink, useMatch, useNavigate, useResolvedPath } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import {
  BotIcon,
  CalendarIcon,
  ChartColumnIcon,
  CircleCheckIcon,
  CircleQuestionMarkIcon,
  FileTextIcon,
  FolderOpenIcon,
  GiftIcon,
  HandshakeIcon,
  InboxIcon,
  LayoutDashboardIcon,
  LinkIcon,
  LogOutIcon,
  MegaphoneIcon,
  MessageCircleReplyIcon,
  NewspaperIcon,
  PanelLeftCloseIcon,
  PanelLeftOpenIcon,
  SearchIcon,
  SettingsIcon,
  Share2Icon,
  ShieldIcon,
  SquarePenIcon,
  TargetIcon,
  TrophyIcon,
  WorkflowIcon,
  UserIcon,
  WandSparklesIcon,
  XIcon,
  ZapIcon,
  type IconProps,
} from '@olli-social/icons/react'
import { cn, getInitials } from '@/lib/utils'
import { WorkspaceSwitcher } from './WorkspaceSwitcher'
import { ConnectAgentTile } from './ConnectAgentTile'
import { GetMobileAppTile } from './GetMobileAppTile'
import { NotificationBell } from './NotificationBell'
import { useModuleFlag } from '@/hooks/usePlanFeatures'
import { useRole } from '@/hooks/useRole'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useAuth } from '@/hooks/useAuth'
import { useAuthStore } from '@/stores/authStore'
import { navCountsApi, type NavCounts } from '@/api/navCounts'
import { Avatar, AvatarFallback, AvatarImage } from '@/components/ui/avatar'
import {
  DropdownMenu, DropdownMenuContent, DropdownMenuItem,
  DropdownMenuLabel, DropdownMenuSeparator, DropdownMenuTrigger,
} from '@/components/ui/dropdown-menu'
import { Tooltip, TooltipContent, TooltipProvider, TooltipTrigger } from '@/components/ui/tooltip'

type Icon = ComponentType<IconProps>

export interface NavItem {
  label: string
  icon: Icon
  path: string
  flag?: string
  adminOnly?: boolean
  count?: keyof NavCounts
}

// Groups are separated by space, not rules (spec 4.1).
export const NAV_GROUPS: NavItem[][] = [
  [{ label: 'Dashboard', icon: LayoutDashboardIcon, path: 'dashboard' }],
  [
    { label: 'Campaigns', icon: MegaphoneIcon, path: 'campaigns' },
    { label: 'Compose', icon: SquarePenIcon, path: 'compose' },
    { label: 'Drafts', icon: FileTextIcon, path: 'drafts', count: 'drafts_unscheduled' },
    { label: 'Approvals', icon: CircleCheckIcon, path: 'approvals', flag: 'ai-agents', count: 'approvals_waiting' },
    { label: 'Calendar', icon: CalendarIcon, path: 'calendar' },
  ],
  [
    { label: 'Feed', icon: NewspaperIcon, path: 'feed', flag: 'feed' },
    { label: 'Library', icon: FolderOpenIcon, path: 'library' },
    { label: 'Studio', icon: WandSparklesIcon, path: 'studio', flag: 'studio' },
    { label: 'Automations', icon: WorkflowIcon, path: 'automations', flag: 'automations' },
    { label: 'Comment to DM', icon: MessageCircleReplyIcon, path: 'comment-campaigns', flag: 'comment_campaigns' },
    { label: 'Link in bio', icon: LinkIcon, path: 'link-in-bio', flag: 'link_in_bio' },
  ],
  [
    { label: 'Analytics', icon: ChartColumnIcon, path: 'analytics', flag: 'analytics' },
    { label: 'Amplification', icon: ZapIcon, path: 'amplification', flag: 'amplify', count: 'amplification_open' },
    { label: 'Leaderboard', icon: TrophyIcon, path: 'leaderboard', flag: 'leaderboard' },
    { label: 'Goals', icon: TargetIcon, path: 'goals', flag: 'goals' },
    { label: 'Prospecting', icon: SearchIcon, path: 'prospecting', flag: 'prospecting' },
    { label: 'Inbox', icon: InboxIcon, path: 'inbox', flag: 'social_inbox' },
    { label: 'Incentives', icon: GiftIcon, path: 'incentives', flag: 'incentives' },
    { label: 'Partnerships', icon: HandshakeIcon, path: 'partnerships', flag: 'partnerships' },
  ],
]

const FOOT_ITEMS: NavItem[] = [
  { label: 'Settings', icon: SettingsIcon, path: 'settings', adminOnly: true },
  { label: 'Refer + Earn', icon: Share2Icon, path: 'referrals', flag: 'referrals' },
  { label: 'Help', icon: CircleQuestionMarkIcon, path: 'help' },
]

// Row styles shared by links and buttons in the sidebar.
export const navRowClass =
  'relative flex min-h-[34px] w-full items-center gap-2.5 rounded-lg px-2 py-1.5 text-start text-sm text-text-secondary ' +
  'hover:bg-fill-ghost-neutral-hover hover:text-text-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-focus-ring'

// In the rail a label leaves the screen but stays in the accessibility tree, and a
// tooltip gives the name to mouse users (spec 4.2).
export function RailTooltip({ label, collapsed, children }: { label: string; collapsed: boolean; children: ReactNode }) {
  if (!collapsed) return <>{children}</>
  return (
    <Tooltip>
      <TooltipTrigger asChild>{children}</TooltipTrigger>
      <TooltipContent side="right" className="z-floating">
        {label}
      </TooltipContent>
    </Tooltip>
  )
}

function Count({ value, collapsed }: { value?: number; collapsed: boolean }) {
  // A count of zero shows nothing (spec 4.1).
  if (!value) return null
  return (
    <span
      className={cn(
        'tabular-nums',
        collapsed
          ? 'absolute right-0 top-0 min-w-[15px] rounded-full bg-fill-selected px-[3px] text-center text-[10px] font-semibold leading-[15px] text-text-primary'
          : 'ms-auto text-[13px] text-text-tertiary',
      )}
    >
      <span className="sr-only">, </span>
      {value}
    </span>
  )
}

function NavItemLink({ item, collapsed, counts }: { item: NavItem; collapsed: boolean; counts?: NavCounts }) {
  const enabled = useModuleFlag(item.flag)
  const { isAdmin } = useRole()
  // Worked out here, not by NavLink's className function: in the rail the tooltip's
  // Slot joins className props as strings, so a function className was lost and
  // rail links lost their centring and height.
  const isActive = !!useMatch({ path: useResolvedPath(`/${item.path}`).pathname, end: false })

  if (item.adminOnly && !isAdmin) return null
  if (!enabled) return null

  return (
    <li>
      <RailTooltip label={item.label} collapsed={collapsed}>
        <NavLink
          to={`/${item.path}`}
          className={cn(
            navRowClass,
            collapsed && 'justify-center px-0',
            isActive && 'bg-fill-selected font-semibold text-text-primary hover:bg-fill-selected',
          )}
        >
          <item.icon size={16} aria-hidden className={cn('shrink-0', isActive ? 'text-icon-link' : 'text-icon-secondary')} />
          <span className={cn('olli-nav-label', collapsed && 'sr-only')}>{item.label}</span>
          {item.count && <Count value={counts?.[item.count]} collapsed={collapsed} />}
        </NavLink>
      </RailTooltip>
    </li>
  )
}

function AccountMenu({ collapsed }: { collapsed: boolean }) {
  const { logout } = useAuth()
  const user = useAuthStore((s) => s.user)
  const navigate = useNavigate()
  const name = user?.display_name || user?.email || 'Your account'

  return (
    <DropdownMenu>
      <DropdownMenuTrigger asChild>
        <button
          type="button"
          aria-label={collapsed ? `Account: ${name}` : undefined}
          className={cn(
            'flex min-w-0 items-center gap-2.5 rounded-lg p-1 text-start hover:bg-fill-ghost-neutral-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-focus-ring',
            !collapsed && 'flex-1',
          )}
        >
          <Avatar className="h-7 w-7 shrink-0 border border-border-edge">
            <AvatarImage src={user?.photo_url || undefined} alt="" />
            <AvatarFallback className="bg-surface-muted text-[11px] font-semibold text-text-secondary">
              {getInitials(user?.display_name || user?.email)}
            </AvatarFallback>
          </Avatar>
          <span className={cn('olli-nav-label min-w-0 flex-1 truncate text-sm font-medium text-text-primary', collapsed && 'sr-only')}>
            {name}
          </span>
        </button>
      </DropdownMenuTrigger>
      <DropdownMenuContent side="right" align="end" className="w-56">
        <DropdownMenuLabel>
          <div className="flex flex-col space-y-1">
            <p className="text-sm font-medium">{user?.display_name || 'User'}</p>
            <p className="text-xs text-muted-foreground">{user?.email}</p>
          </div>
        </DropdownMenuLabel>
        <DropdownMenuSeparator />
        <DropdownMenuItem onClick={() => navigate('/settings')}>
          <UserIcon className="mr-2" aria-hidden />
          Settings
        </DropdownMenuItem>
        {user?.superadmin && (
          <DropdownMenuItem asChild>
            <Link to="/superadmin">
              <ShieldIcon className="mr-2" aria-hidden />
              Super Admin
            </Link>
          </DropdownMenuItem>
        )}
        <DropdownMenuSeparator />
        <DropdownMenuItem onClick={logout}>
          <LogOutIcon className="mr-2" aria-hidden />
          Log out
        </DropdownMenuItem>
      </DropdownMenuContent>
    </DropdownMenu>
  )
}

/**
 * The app's sidebar (spec 4.1, 4.2): grouped navigation with counts, Ask Olli and
 * the account in the foot, and a button that collapses it to a rail of icons.
 * The brand row, workspace switcher and account row stay put; only the links
 * between them scroll when the window is too short for them all.
 * Below 960px wide it opens from a menu button instead (MobileNav).
 */
export function Sidebar({
  collapsed,
  onToggle,
  onClose,
  onAskOlli,
  className,
}: {
  collapsed: boolean
  onToggle?: () => void
  /** Shown in the menu panel on narrow screens: a close button takes the collapse button's place. */
  onClose?: () => void
  /** Opens Ask Olli. Leave out when the workspace cannot use it. */
  onAskOlli?: () => void
  className?: string
}) {
  const { workspaceId } = useWorkspace()
  const { data: counts } = useQuery({
    queryKey: ['nav-counts', workspaceId],
    queryFn: () => navCountsApi.get(workspaceId),
    enabled: !!workspaceId,
    staleTime: 1000 * 60,
  })
  const toggleLabel = onClose ? 'Close menu' : collapsed ? 'Expand sidebar' : 'Collapse sidebar'

  return (
    <TooltipProvider delayDuration={300}>
      <aside
        data-collapsed={collapsed || undefined}
        className={cn('olli-sidebar flex min-h-0 flex-col border-e border-border-subtle bg-surface-raised', className)}
      >
        <div className={cn('olli-sidebar-brand flex shrink-0 items-center gap-2.5 px-5 pb-3 pt-[18px]', collapsed && 'flex-col gap-2 px-0 pb-2.5 pt-4')}>
          <img src="/logo.png" alt="" className="h-7 w-7 shrink-0" />
          <span className={cn('olli-nav-label text-[17px] font-semibold tracking-tight text-text-primary', collapsed && 'sr-only')}>
            Olli Social
          </span>
          <button
            type="button"
            onClick={onClose ?? onToggle}
            aria-expanded={onClose ? undefined : !collapsed}
            aria-label={toggleLabel}
            title={toggleLabel}
            className={cn(
              'olli-sidebar-toggle grid h-8 w-8 place-items-center rounded-lg text-icon-secondary hover:bg-fill-ghost-neutral-hover hover:text-text-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-focus-ring',
              !collapsed && 'ms-auto',
            )}
          >
            {onClose ? <XIcon aria-hidden /> : collapsed ? <PanelLeftOpenIcon aria-hidden /> : <PanelLeftCloseIcon aria-hidden />}
          </button>
        </div>

        <div className={cn('olli-sidebar-workspace shrink-0 px-3 pb-3', collapsed && 'px-2.5')}>
          <WorkspaceSwitcher compact={collapsed} />
        </div>

        <div className="olli-sidebar-scroll flex min-h-0 flex-1 flex-col overflow-y-auto overscroll-y-contain pb-3">
          <nav aria-label="Main" className={cn('olli-sidebar-nav px-3', collapsed && 'px-2.5')}>
            {NAV_GROUPS.map((group, index) => (
              <ul key={index} className={cn('space-y-0.5', index > 0 && 'mt-3.5')}>
                {group.map((item) => (
                  <NavItemLink key={item.path} item={item} collapsed={collapsed} counts={counts} />
                ))}
              </ul>
            ))}
          </nav>

          <ul className={cn('olli-sidebar-foot-links mt-auto space-y-0.5 px-3 pt-4', collapsed && 'px-2.5')}>
            {onAskOlli && (
              <li>
                <RailTooltip label="Ask Olli" collapsed={collapsed}>
                  <button
                    type="button"
                    onClick={onAskOlli}
                    className={cn(
                      navRowClass,
                      'font-medium text-text-link hover:bg-fill-ghost-hover hover:text-text-link',
                      collapsed && 'justify-center px-0',
                    )}
                  >
                    <BotIcon size={16} className="shrink-0 text-icon-link" aria-hidden />
                    <span className={cn('olli-nav-label', collapsed && 'sr-only')}>Ask Olli</span>
                  </button>
                </RailTooltip>
              </li>
            )}
            <ConnectAgentTile collapsed={collapsed} />
            <GetMobileAppTile collapsed={collapsed} />
            {FOOT_ITEMS.map((item) => (
              <NavItemLink key={item.path} item={item} collapsed={collapsed} />
            ))}
          </ul>
        </div>

        <div
          className={cn(
            'olli-sidebar-me flex shrink-0 items-center gap-1 border-t border-border-subtle py-3 pe-3 ps-4',
            collapsed && 'flex-col px-0 py-2.5',
          )}
        >
          <AccountMenu collapsed={collapsed} />
          <NotificationBell />
        </div>
      </aside>
    </TooltipProvider>
  )
}
