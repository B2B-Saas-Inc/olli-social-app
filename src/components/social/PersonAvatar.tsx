import { cn } from '@/lib/utils'

const LOOKS = [
  { skin: '#F1C7A5', hair: '#4A2F27', top: '--olli-color-chart-6', hairPath: 'M11 20c-1-9 3-13 9-13s10 4 9 13c-1-4-3-6-5-7-3 2-8 2-10 1-2 1-3 3-3 6Z' },
  { skin: '#8D5A3C', hair: '#1F1512', top: '--olli-color-chart-5', hairPath: 'M10 26c-2-3-2-6-1-9 0-7 5-11 11-11s11 4 11 11c1 3 1 6-1 9-1-2-2-4-2-8-2-1-4-3-5-5-3 3-7 5-11 5 0 4-1 6-2 8Z' },
  { skin: '#E0A57E', hair: '#A8552B', top: '--olli-color-chart-8', hairPath: 'M10 31c-2-4-1-9-1-14C9 10 14 6 20 6s11 4 11 11c0 5 1 10-1 14l-3-2V17c-4 0-8-2-10-4-1 2-2 4-4 5v11Z' },
  { skin: '#C98B62', hair: '#2B2A33', top: '--olli-color-chart-4', hairPath: 'M11 18c-1-8 4-11 9-11 6 0 11 3 9 11l-2-4c-5 1-10 0-13-1Z' },
]

/**
 * An illustrated face for someone on a network whose picture Olli does not have.
 * The same name always gets the same face. Decorative: the name is beside it.
 */
export function PersonAvatar({ name, className }: { name: string; className?: string }) {
  const seed = [...name].reduce((sum, letter) => sum + (letter.codePointAt(0) ?? 0), 0)
  const look = LOOKS[seed % LOOKS.length]!
  return (
    <svg viewBox="0 0 40 40" aria-hidden data-person-avatar className={cn('h-8 w-8 shrink-0 rounded-full bg-fill-brand-subtle', className)}>
      <path d="M6 42c0-9 6-12 14-12s14 3 14 12Z" style={{ fill: `var(${look.top})` }} />
      <path d="M16.5 25h7v6.5a3.5 3.5 0 0 1-7 0Z" fill={look.skin} />
      <ellipse cx="20" cy="19" rx="7.5" ry="8.5" fill={look.skin} />
      <path d={look.hairPath} fill={look.hair} />
      <circle cx="17.2" cy="19.5" r=".9" fill="#1F1512" />
      <circle cx="22.8" cy="19.5" r=".9" fill="#1F1512" />
      <path d="M17.5 23.2c1.5 1.4 3.5 1.4 5 0" fill="none" stroke="#1F1512" strokeWidth="1" strokeLinecap="round" />
    </svg>
  )
}
