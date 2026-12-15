import { useState } from 'react'
import { useNavigate } from 'react-router-dom'
import {
  BellIcon as Bell, ZapIcon as Zap, TargetIcon as Target, MessageSquareIcon as MessageSquare,
  CalendarIcon as Calendar, SettingsIcon as Settings, CheckIcon as Check,
} from '@olli-social/icons/react'
import { useNotifications } from '@/hooks/useNotifications'
import { useIsSubscriptionBlocked } from '@/hooks/useSubscriptionBlock'
import { Button } from '@/components/ui/button'
import { Tabs, TabsList, TabsTrigger } from '@/components/ui/tabs'
import {
  Popover,
  PopoverContent,
  PopoverTrigger,
} from '@/components/ui/popover'
import { cn, formatRelative } from '@/lib/utils'
import type { Notification } from '@/types'

type NotificationFilter = 'all' | 'campaign' | 'amplification' | 'support' | 'calendar' | 'system'

const SYSTEM_NOTIFICATION = { icon: Settings, color: 'text-text-secondary' }
const TYPE_CONFIG: Record<string, { icon: React.ElementType; color: string }> = {
  campaign: { icon: Target, color: 'text-status-info-text' },
  amplification: { icon: Zap, color: 'text-status-warning-text' },
  support: { icon: MessageSquare, color: 'text-status-positive-text' },
  calendar: { icon: Calendar, color: 'text-text-link' },
}

function getTypeConfig(type: string) {
  return TYPE_CONFIG[type] || SYSTEM_NOTIFICATION
}

function getNotificationLink(notification: Notification): string | null {
  const data = notification.data as Record<string, unknown> | null
  if (data?.link && typeof data.link === 'string') return data.link
  const type = notification.notification_type
  if (type === 'campaign' || type?.startsWith('campaign_')) return '/campaigns'
  if (type === 'amplification' || type?.startsWith('amplification_')) return '/amplification'
  if (type === 'support' || type?.startsWith('support_')) return '/support'
  if (type === 'calendar' || type?.startsWith('calendar_')) return '/calendar'
  return null
}

function matchesFilter(notification: Notification, filter: NotificationFilter): boolean {
  if (filter === 'all') return true
  const type = notification.notification_type || ''
  return type === filter || type.startsWith(`${filter}_`)
}

function NotificationItem({
  notification,
  onClick,
}: {
  notification: Notification
  onClick: () => void
}) {
  const config = getTypeConfig(notification.notification_type)
  const Icon = config.icon

  return (
    <button
      onClick={onClick}
      className={cn(
        'flex w-full items-start gap-3 px-4 py-3 text-left hover:bg-accent transition-colors',
        !notification.read && 'bg-status-info-subtle/50'
      )}
    >
      {/* Unread indicator */}
      <div className="flex items-center pt-1">
        <div
          className={cn(
            'h-2 w-2 rounded-full shrink-0',
            notification.read ? 'bg-transparent' : 'bg-status-info-fill'
          )}
        />
      </div>

      {/* Type icon */}
      <div className={cn('mt-0.5 shrink-0', config.color)}>
        <Icon className="h-4 w-4" />
      </div>

      {/* Content */}
      <div className="flex-1 min-w-0">
        <p className={cn('text-sm', !notification.read && 'font-medium')}>
          {notification.title}
        </p>
        {notification.body && (
          <p className="text-xs text-muted-foreground line-clamp-2 mt-0.5">
            {notification.body}
          </p>
        )}
        <p className="text-xs text-muted-foreground mt-1">
          {formatRelative(notification.created_at)}
        </p>
      </div>
    </button>
  )
}

export function NotificationBell() {
  const { notifications, unreadCount, markAsRead, markAllRead } = useNotifications()
  const navigate = useNavigate()
  const isBlocked = useIsSubscriptionBlocked()
  const [filter, setFilter] = useState<NotificationFilter>('all')
  const [open, setOpen] = useState(false)

  const filteredNotifications = notifications.filter((n) => matchesFilter(n, filter))
  const visibleNotifications = filteredNotifications.slice(0, 10)

  const handleNotificationClick = (notification: Notification) => {
    if (!notification.read) {
      markAsRead(notification.id)
    }
    const link = getNotificationLink(notification)
    if (link) {
      setOpen(false)
      navigate(link)
    }
  }

  const handleViewAll = () => {
    setOpen(false)
    navigate('/settings?tab=notifications')
  }

  return (
    <Popover open={open} onOpenChange={setOpen}>
      <PopoverTrigger asChild>
        <Button
          variant="ghost"
          size="icon"
          className="relative h-9 w-9 text-text-secondary"
          aria-label={unreadCount > 0 ? `Notifications, ${unreadCount} unread` : 'Notifications'}
          title="Notifications"
        >
          <Bell className="h-4 w-4" aria-hidden />
          {unreadCount > 0 && (
            <span
              aria-hidden
              className="absolute right-2 top-2 h-2 w-2 rounded-full bg-status-negative-fill ring-2 ring-surface-raised"
            />
          )}
        </Button>
      </PopoverTrigger>
      <PopoverContent side="right" align="end" className="w-96 p-0">
        {/* Header */}
        <div className="flex items-center justify-between px-4 py-3 border-b">
          <h4 className="font-semibold text-sm">Notifications</h4>
          {unreadCount > 0 && (
            <button
              onClick={() => markAllRead()}
              className="flex items-center gap-1 text-xs text-primary hover:underline"
            >
              <Check className="h-3 w-3" />
              Mark all as read
            </button>
          )}
        </div>

        {/* Filter tabs */}
        <div className="px-4 pt-2 pb-1 border-b">
          <Tabs
            value={filter}
            onValueChange={(v) => setFilter(v as NotificationFilter)}
          >
            <TabsList className="h-8 w-full justify-start bg-transparent p-0 gap-0">
              <TabsTrigger value="all" className="text-xs h-7 px-2 data-[state=active]:bg-muted">
                All
              </TabsTrigger>
              <TabsTrigger value="campaign" className="text-xs h-7 px-2 data-[state=active]:bg-muted">
                Campaign
              </TabsTrigger>
              <TabsTrigger value="amplification" className="text-xs h-7 px-2 data-[state=active]:bg-muted">
                Amplify
              </TabsTrigger>
              <TabsTrigger value="support" className="text-xs h-7 px-2 data-[state=active]:bg-muted">
                Support
              </TabsTrigger>
              <TabsTrigger value="calendar" className="text-xs h-7 px-2 data-[state=active]:bg-muted">
                Calendar
              </TabsTrigger>
              <TabsTrigger value="system" className="text-xs h-7 px-2 data-[state=active]:bg-muted">
                System
              </TabsTrigger>
            </TabsList>
          </Tabs>
        </div>

        {/* Notification list */}
        <div className="max-h-[400px] overflow-y-auto">
          {visibleNotifications.length === 0 ? (
            <div className="flex flex-col items-center justify-center py-10 text-center">
              <Bell className="h-8 w-8 text-muted-foreground/40 mb-2" />
              <p className="px-4 text-sm text-muted-foreground">
                {isBlocked ? 'Notifications are unavailable until the subscription is restored.' : 'No notifications'}
              </p>
              {!isBlocked && filter !== 'all' && (
                <p className="text-xs text-muted-foreground mt-1">
                  Try switching to &quot;All&quot; to see everything.
                </p>
              )}
            </div>
          ) : (
            <div className="divide-y">
              {visibleNotifications.map((notification) => (
                <NotificationItem
                  key={notification.id}
                  notification={notification}
                  onClick={() => handleNotificationClick(notification)}
                />
              ))}
            </div>
          )}
        </div>

        {/* Footer */}
        {filteredNotifications.length > 10 && (
          <div className="border-t px-4 py-2">
            <button
              onClick={handleViewAll}
              className="text-xs text-primary hover:underline w-full text-center"
            >
              View all notifications
            </button>
          </div>
        )}
      </PopoverContent>
    </Popover>
  )
}
