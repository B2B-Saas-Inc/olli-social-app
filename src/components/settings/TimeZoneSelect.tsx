import { useMemo } from 'react'

// Every IANA zone the browser knows, with the browser's own zone offered first.
function timeZoneNames(): string[] {
  const intl = Intl as typeof Intl & { supportedValuesOf?: (key: string) => string[] }
  const names = intl.supportedValuesOf?.('timeZone') ?? []
  return names.includes('UTC') ? names : ['UTC', ...names]
}

export function browserTimeZone(): string {
  return Intl.DateTimeFormat().resolvedOptions().timeZone || 'UTC'
}

export function TimeZoneSelect({
  id,
  value,
  onChange,
  disabled,
}: {
  id?: string
  value: string
  onChange: (zone: string) => void
  disabled?: boolean
}) {
  const zones = useMemo(() => {
    const names = timeZoneNames()
    return names.includes(value) ? names : [value, ...names]
  }, [value])
  const local = browserTimeZone()

  return (
    <select
      id={id}
      value={value}
      disabled={disabled}
      onChange={(event) => onChange(event.target.value)}
      className="flex h-10 w-full rounded-lg border border-input bg-surface-raised px-3 text-sm text-text-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring disabled:opacity-50"
    >
      {local !== value && zones.includes(local) && (
        <optgroup label="Your browser">
          <option value={local}>{local.replace(/_/g, ' ')}</option>
        </optgroup>
      )}
      <optgroup label="All time zones">
        {zones.map((zone) => (
          <option key={zone} value={zone}>
            {zone.replace(/_/g, ' ')}
          </option>
        ))}
      </optgroup>
    </select>
  )
}
