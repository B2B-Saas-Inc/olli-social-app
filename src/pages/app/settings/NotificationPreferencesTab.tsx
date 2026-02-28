import { useState, useEffect, useMemo } from 'react'
import { Zap, Target, MessageSquare, Calendar, Bell, Info } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import {
  useNotificationPreferences,
  useUpdateNotificationPreferences,
} from '@/hooks/useNotificationPreferences'
import type {
  NotificationPreferences,
  NotificationChannelPrefs,
} from '@/api/notificationPreferences'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Button } from '@/components/ui/button'
import { Switch } from '@/components/ui/switch'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import {
  Tooltip,
  TooltipContent,
  TooltipProvider,
  TooltipTrigger,
} from '@/components/ui/tooltip'

type NotificationType = keyof NotificationPreferences
type Channel = keyof NotificationChannelPrefs

interface RowConfig {
  key: NotificationType
  label: string
  icon: React.ElementType
}

const NOTIFICATION_ROWS: RowConfig[] = [
  { key: 'amplification', label: 'Amplification Requests', icon: Zap },
  { key: 'campaign', label: 'Campaign Assignments', icon: Target },
  { key: 'support', label: 'Support Ticket Replies', icon: MessageSquare },
  { key: 'calendar', label: 'Calendar Reminders', icon: Calendar },
  { key: 'system', label: 'System Announcements', icon: Bell },
]

const CHANNELS: { key: Channel; label: string }[] = [
  { key: 'in_app', label: 'In-App' },
  { key: 'slack', label: 'Slack' },
  { key: 'email', label: 'Email' },
]

const DEFAULT_PREFS: NotificationPreferences = {
  amplification: { in_app: true, slack: false, email: true },
  campaign: { in_app: true, slack: false, email: true },
  support: { in_app: true, slack: false, email: true },
  calendar: { in_app: true, slack: false, email: false },
  system: { in_app: true, slack: false, email: true },
}

export function NotificationPreferencesTab({ slackConnected = false }: { slackConnected?: boolean }) {
  const { workspaceId } = useWorkspace()
  const prefsQuery = useNotificationPreferences(workspaceId)
  const updateMutation = useUpdateNotificationPreferences(workspaceId)

  const serverPrefs = prefsQuery.data
  const [localPrefs, setLocalPrefs] = useState<NotificationPreferences>(DEFAULT_PREFS)

  useEffect(() => {
    if (serverPrefs) {
      const merged = {} as NotificationPreferences
      for (const key of Object.keys(DEFAULT_PREFS) as NotificationType[]) {
        merged[key] = { ...DEFAULT_PREFS[key], ...(serverPrefs[key] ?? {}) }
      }
      setLocalPrefs(merged)
    }
  }, [serverPrefs])

  const hasChanges = useMemo(() => {
    if (!serverPrefs) return false
    return JSON.stringify(localPrefs) !== JSON.stringify(serverPrefs)
  }, [localPrefs, serverPrefs])

  const handleToggle = (type: NotificationType, channel: Channel, checked: boolean) => {
    setLocalPrefs((prev) => ({
      ...prev,
      [type]: {
        ...prev[type],
        [channel]: checked,
      },
    }))
  }

  const handleSave = () => {
    updateMutation.mutate(localPrefs)
  }

  if (prefsQuery.isLoading) {
    return <LoadingSpinner />
  }

  return (
    <div className="space-y-6">
      <div>
        <h3 className="text-lg font-semibold">Notification Preferences</h3>
        <p className="text-sm text-muted-foreground mt-1">
          Choose how you want to be notified for each type of activity.
        </p>
      </div>

      <Card>
        <CardHeader className="pb-3">
          <CardTitle className="text-base">Channels</CardTitle>
        </CardHeader>
        <CardContent>
          <TooltipProvider>
            {/* Table header */}
            <div className="grid grid-cols-[1fr_80px_80px_80px] gap-4 items-center pb-3 border-b mb-1">
              <div className="text-sm font-medium text-muted-foreground">
                Notification Type
              </div>
              {CHANNELS.map((ch) => (
                <div
                  key={ch.key}
                  className="text-sm font-medium text-muted-foreground text-center"
                >
                  {ch.label}
                </div>
              ))}
            </div>

            {/* Rows */}
            {NOTIFICATION_ROWS.map((row) => {
              const Icon = row.icon
              return (
                <div
                  key={row.key}
                  className="grid grid-cols-[1fr_80px_80px_80px] gap-4 items-center py-3 border-b last:border-0"
                >
                  <div className="flex items-center gap-3">
                    <div className="flex h-8 w-8 items-center justify-center rounded-md bg-muted">
                      <Icon className="h-4 w-4 text-muted-foreground" />
                    </div>
                    <span className="text-sm font-medium">{row.label}</span>
                  </div>
                  {CHANNELS.map((ch) => {
                    const isSlack = ch.key === 'slack'
                    const disabled = isSlack && !slackConnected

                    if (disabled) {
                      return (
                        <div key={ch.key} className="flex justify-center">
                          <Tooltip>
                            <TooltipTrigger asChild>
                              <div className="relative">
                                <Switch
                                  checked={false}
                                  disabled
                                  aria-label={`${row.label} ${ch.label}`}
                                />
                                <Info className="absolute -top-1 -right-1 h-3 w-3 text-muted-foreground" />
                              </div>
                            </TooltipTrigger>
                            <TooltipContent>
                              <p>Connect Slack to enable</p>
                            </TooltipContent>
                          </Tooltip>
                        </div>
                      )
                    }

                    return (
                      <div key={ch.key} className="flex justify-center">
                        <Switch
                          checked={localPrefs[row.key][ch.key]}
                          onCheckedChange={(checked) =>
                            handleToggle(row.key, ch.key, checked)
                          }
                          aria-label={`${row.label} ${ch.label}`}
                        />
                      </div>
                    )
                  })}
                </div>
              )
            })}
          </TooltipProvider>
        </CardContent>
      </Card>

      {hasChanges && (
        <div className="flex justify-end">
          <Button onClick={handleSave} disabled={updateMutation.isPending}>
            {updateMutation.isPending ? 'Saving...' : 'Save Preferences'}
          </Button>
        </div>
      )}
    </div>
  )
}
