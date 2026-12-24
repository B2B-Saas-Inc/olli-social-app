import { useState } from 'react'
import { cn } from '@/lib/utils'
import { networkName } from '@/lib/social'

// Each network's mark in its brand colour, drawn on a 24 by 24 grid. Used wherever a
// post or account needs to say which network it belongs to at a glance.
const BRAND: Record<string, string> = {
  linkedin: '#0A66C2',
  twitter: '#000000',
  facebook: '#0866FF',
  instagram: '#E4405F',
  threads: '#000000',
  bluesky: '#1185FE',
  youtube: '#FF0000',
  reddit: '#FF4500',
}

function Mark({ platform }: { platform: string }) {
  switch (platform) {
    case 'linkedin':
      return (
        <path d="M20.45 20.45h-3.55v-5.57c0-1.33-.03-3.04-1.85-3.04-1.85 0-2.14 1.45-2.14 2.94v5.67H9.35V9h3.41v1.56h.05c.48-.9 1.64-1.85 3.37-1.85 3.6 0 4.27 2.37 4.27 5.46v6.28ZM5.34 7.43a2.06 2.06 0 1 1 0-4.12 2.06 2.06 0 0 1 0 4.12Zm1.78 13.02H3.56V9h3.56v11.45ZM22.22 0H1.77C.79 0 0 .77 0 1.73v20.54C0 23.23.79 24 1.77 24h20.45c.98 0 1.78-.77 1.78-1.73V1.73C24 .77 23.2 0 22.22 0Z" />
      )
    case 'twitter':
      return <path d="M18.9 1.15h3.68l-8.04 9.19L24 22.85h-7.41l-5.8-7.58-6.64 7.58H.47l8.6-9.83L0 1.15h7.59l5.25 6.93 6.06-6.93Zm-1.29 19.5h2.04L6.49 3.24H4.3l13.31 17.41Z" />
    case 'facebook':
      return (
        <path d="M9.1 23.69v-7.98H6.63v-3.67H9.1v-1.58c0-4.09 1.85-5.98 5.86-5.98.76 0 2.07.15 2.61.3v3.32c-.28-.03-.78-.05-1.39-.05-1.97 0-2.73.75-2.73 2.69v1.3h3.92l-.67 3.67h-3.25v8.24C19.4 23.24 24 18.18 24 12.04 24 5.42 18.63.04 12 .04S0 5.42 0 12.04c0 5.63 3.87 10.35 9.1 11.65Z" />
      )
    case 'instagram':
      return (
        <>
          <rect x="2" y="2" width="20" height="20" rx="5.5" fill="none" stroke="currentColor" strokeWidth="2.2" />
          <circle cx="12" cy="12" r="4.6" fill="none" stroke="currentColor" strokeWidth="2.2" />
          <circle cx="17.6" cy="6.4" r="1.4" />
        </>
      )
    case 'threads':
      return (
        <path d="M16.9 11.1c-.1 0-.2-.1-.3-.1-.2-3-1.8-4.7-4.6-4.7-1.7 0-3.1.7-3.9 2l1.5 1c.6-.9 1.5-1.1 2.4-1.1 1 0 1.7.3 2.2.9.3.4.6 1 .7 1.7a12 12 0 0 0-2.8-.1c-2.8.2-4.6 1.8-4.5 4.1.1 1.2.7 2.2 1.7 2.8.8.5 1.9.8 3 .7 1.5-.1 2.6-.6 3.4-1.6.6-.7 1-1.7 1.1-2.9.7.4 1.2 1 1.5 1.6.5 1.2.5 3.1-1 4.6-1.3 1.3-2.9 1.9-5.3 1.9-2.6 0-4.6-.9-5.9-2.5C5.3 17.9 4.7 15.6 4.6 12.9c0-2.7.7-5 1.9-6.5C7.8 4.8 9.8 4 12.4 4c2.6 0 4.6.8 6 2.5.7.8 1.2 1.8 1.5 3l1.8-.5c-.4-1.5-1-2.7-1.9-3.8C18 3.1 15.6 2.1 12.4 2.1h-.1c-3.1 0-5.5 1-7.1 3-1.5 1.8-2.2 4.4-2.3 7.7v.1c0 3.3.8 5.9 2.3 7.7 1.6 2 4 3 7.1 3h.1c2.8 0 4.7-.7 6.3-2.3 2.1-2.1 2-4.7 1.3-6.3-.5-1.2-1.4-2.1-2.7-2.9Zm-4.8 4.5c-1.2.1-2.4-.5-2.5-1.5 0-.8.6-1.7 2.4-1.8h.6c.7 0 1.3.1 1.9.2-.2 2.7-1.4 3-2.4 3.1Z" />
      )
    case 'bluesky':
      return (
        <path d="M12 10.8c-1.09-2.11-4.05-6.05-6.8-8C2.57.94 1.56 1.27.9 1.57.14 1.91 0 3.08 0 3.77c0 .69.38 5.65.62 6.48.82 2.74 3.71 3.66 6.38 3.36l.42-.05c-3.91.58-7.39 2-2.83 7.08 5.01 5.19 6.87-1.11 7.82-4.31.95 3.2 2.05 9.27 7.73 4.31 4.27-4.31 1.17-6.5-2.74-7.08l-.41-.05c2.67.3 5.57-.63 6.38-3.36.25-.83.63-5.79.63-6.48 0-.69-.14-1.86-.9-2.2-.66-.3-1.67-.62-4.3 1.24C16.05 4.75 13.09 8.69 12 10.8Z" />
      )
    case 'youtube':
      return (
        <path d="M23.5 6.19a3.02 3.02 0 0 0-2.12-2.14C19.5 3.55 12 3.55 12 3.55s-7.5 0-9.38.5A3.02 3.02 0 0 0 .5 6.19C0 8.07 0 12 0 12s0 3.93.5 5.81a3.02 3.02 0 0 0 2.12 2.14c1.88.5 9.38.5 9.38.5s7.5 0 9.38-.5a3.02 3.02 0 0 0 2.12-2.14C24 15.93 24 12 24 12s0-3.93-.5-5.81ZM9.55 15.57V8.43L15.82 12l-6.27 3.57Z" />
      )
    case 'reddit':
      return (
        <>
          <path fillRule="evenodd" d="M12 8c5.52 0 10 3.13 10 7s-4.48 7-10 7S2 18.87 2 15s4.48-7 10-7ZM8.2 12.4a1.7 1.7 0 1 0 0 3.4 1.7 1.7 0 0 0 0-3.4Zm7.6 0a1.7 1.7 0 1 0 0 3.4 1.7 1.7 0 0 0 0-3.4ZM8.1 17.6c.9 1.3 2.3 1.9 3.9 1.9s3-.6 3.9-1.9l-1.1-.7c-.6.9-1.6 1.3-2.8 1.3s-2.2-.4-2.8-1.3l-1.1.7Z" />
          <circle cx="2.8" cy="11.6" r="2.3" />
          <circle cx="21.2" cy="11.6" r="2.3" />
          <circle cx="18" cy="4" r="2" />
          <path d="m12 8.6 1.2-5.4 4.6 1" fill="none" stroke="currentColor" strokeWidth="1.3" strokeLinejoin="round" />
        </>
      )
    default:
      return <circle cx="12" cy="12" r="9" fill="none" stroke="currentColor" strokeWidth="2" />
  }
}

/** A network's logo. Decorative unless `label` is set, when it is announced by name. */
export function NetworkLogo({
  platform,
  className,
  label = false,
  mono = false,
}: {
  platform: string | null | undefined
  className?: string
  /** Announce the network's name to screen readers. */
  label?: boolean
  /** Draw in the current text colour instead of the brand colour. */
  mono?: boolean
}) {
  if (!platform) return null
  return (
    <svg
      viewBox="0 0 24 24"
      fill="currentColor"
      className={cn('h-4 w-4 shrink-0', className)}
      style={mono ? undefined : { color: BRAND[platform] }}
      role={label ? 'img' : undefined}
      aria-label={label ? networkName(platform) : undefined}
      aria-hidden={label ? undefined : true}
      data-network={platform}
    >
      <Mark platform={platform} />
    </svg>
  )
}

/**
 * An account's picture with its network's logo in the corner, so a glance says who
 * posts and where. Falls back to initials when there is no picture.
 */
export function AccountBadge({
  platform,
  name,
  avatarUrl,
  size = 'sm',
  className,
}: {
  platform: string | null | undefined
  name: string | null | undefined
  avatarUrl?: string | null
  size?: 'xs' | 'sm' | 'md'
  className?: string
}) {
  // A network's picture address can stop working; the initials take over.
  const [broken, setBroken] = useState<string | null>(null)
  const box = { xs: 'h-4 w-4 text-[8px]', sm: 'h-6 w-6 text-[10px]', md: 'h-10 w-10 text-sm' }[size]
  const logo = { xs: 'h-2.5 w-2.5 -bottom-0.5 -right-1', sm: 'h-3 w-3 -bottom-0.5 -right-1', md: 'h-4 w-4 -bottom-0.5 -right-0.5' }[size]
  const initials = (name ?? '')
    .split(/\s+/)
    .filter(Boolean)
    .slice(0, 2)
    .map((part) => part[0]?.toUpperCase())
    .join('')
  return (
    <span className={cn('relative inline-flex shrink-0', className)}>
      {avatarUrl && avatarUrl !== broken ? (
        <img src={avatarUrl} alt="" className={cn(box, 'rounded-full object-cover bg-surface-muted')} referrerPolicy="no-referrer" onError={() => setBroken(avatarUrl)} />
      ) : (
        <span className={cn(box, 'inline-flex items-center justify-center rounded-full bg-fill-brand-subtle font-medium text-text-secondary')}>
          {initials || '?'}
        </span>
      )}
      {platform && (
        <span className={cn('absolute rounded-full bg-surface-raised p-px', logo)}>
          <NetworkLogo platform={platform} className="h-full w-full" />
        </span>
      )}
    </span>
  )
}
