// Notification preferences as the API stores them: one row per category, one
// switch per channel. Kept free of React and the API client so it can be
// tested with node --test.

export const NOTIFICATION_CATEGORIES = [
  'amplification',
  'campaign',
  'support',
  'calendar',
  'system',
] as const

export const NOTIFICATION_CHANNELS = ['in_app', 'slack', 'email'] as const

export type NotificationCategory = (typeof NOTIFICATION_CATEGORIES)[number]
export type NotificationChannel = (typeof NOTIFICATION_CHANNELS)[number]
export type NotificationChannelPrefs = Record<NotificationChannel, boolean>
export type NotificationPreferences = Record<NotificationCategory, NotificationChannelPrefs>
export type PartialNotificationPreferences = Partial<
  Record<string, Partial<Record<string, boolean | null>>>
>

// Same as NotificationPreference::DEFAULT_PREFERENCES. The API sends its own
// copy with every read; this is only used if it does not.
export const FALLBACK_DEFAULTS: NotificationPreferences = {
  amplification: { in_app: true, slack: true, email: true },
  campaign: { in_app: true, slack: false, email: true },
  support: { in_app: true, slack: false, email: true },
  calendar: { in_app: true, slack: true, email: false },
  system: { in_app: true, slack: false, email: false },
}

export interface NotificationPreferencesState {
  preferences: NotificationPreferences
  defaults: NotificationPreferences
}

// Fills every category and channel: a saved value wins, then the default.
export function resolvePreferences(
  saved: PartialNotificationPreferences | null | undefined,
  defaults: PartialNotificationPreferences | null | undefined = FALLBACK_DEFAULTS
): NotificationPreferences {
  const result = {} as NotificationPreferences
  for (const category of NOTIFICATION_CATEGORIES) {
    const row = {} as NotificationChannelPrefs
    for (const channel of NOTIFICATION_CHANNELS) {
      const value =
        saved?.[category]?.[channel] ??
        defaults?.[category]?.[channel] ??
        FALLBACK_DEFAULTS[category][channel]
      row[channel] = Boolean(value)
    }
    result[category] = row
  }
  return result
}

// Reads GET or PATCH /notification_preferences:
// { data: { attributes: { preferences, defaults } } }.
export function parsePreferencesResponse(body: unknown): NotificationPreferencesState {
  const attributes = (body as { data?: { attributes?: Record<string, unknown> } })?.data
    ?.attributes
  const defaults = resolvePreferences(
    attributes?.defaults as PartialNotificationPreferences | undefined
  )
  return {
    preferences: resolvePreferences(
      attributes?.preferences as PartialNotificationPreferences | undefined,
      defaults
    ),
    defaults,
  }
}

export function samePreferences(a: NotificationPreferences, b: NotificationPreferences): boolean {
  return NOTIFICATION_CATEGORIES.every((category) =>
    NOTIFICATION_CHANNELS.every((channel) => a[category][channel] === b[category][channel])
  )
}

export function setChannel(
  preferences: NotificationPreferences,
  category: NotificationCategory,
  channel: NotificationChannel,
  enabled: boolean
): NotificationPreferences {
  return { ...preferences, [category]: { ...preferences[category], [channel]: enabled } }
}
