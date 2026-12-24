import { useState } from 'react'
import { Bar, BarChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts'
import { NetworkLogo } from '@/components/social/NetworkLogo'
import { networkName } from '@/lib/social'
import { cn, formatDate, formatNumber } from '@/lib/utils'
import { periodRange, postsByDay, type Day, type DayMetric } from '@/utils/analyticsDays'
import type { PostAnalyticsEntry } from '@/types/analytics'

const METRICS: { value: DayMetric; label: string; title: string }[] = [
  { value: 'impressions', label: 'Impressions', title: 'Impressions and views, by the day a post went out' },
  { value: 'engagement', label: 'Engagement', title: 'Likes, comments and shares, by the day a post went out' },
  { value: 'posts', label: 'Posts', title: 'Posts published each day' },
]

function DayTooltip({ active, payload, metric }: { active?: boolean; payload?: { payload: Day }[]; metric: DayMetric }) {
  const day = payload?.[0]?.payload
  if (!active || !day) return null
  const networks = [...day.networks].sort((a, b) => b[metric] - a[metric])
  return (
    <div className="min-w-[170px] rounded-md border border-border-subtle bg-surface-raised p-3 text-sm shadow-md">
      <p className="text-text-secondary">{formatDate(day.date, 'EEE, MMM d')}</p>
      <p className="text-lg font-semibold tabular-nums text-text-primary">{formatNumber(day[metric])}</p>
      <ul className="mt-1 space-y-1">
        {networks.map((network) => (
          <li key={network.platform} className="flex items-center gap-2 text-text-secondary">
            <NetworkLogo platform={network.platform} className="h-3.5 w-3.5" />
            <span className="mr-auto">{networkName(network.platform)}</span>
            <span className="tabular-nums text-text-primary">{formatNumber(network[metric])}</span>
          </li>
        ))}
      </ul>
      {networks.length === 0 && <p className="text-text-secondary">Nothing published</p>}
    </div>
  )
}

export function DayChart({ posts, period }: { posts: PostAnalyticsEntry[]; period: string }) {
  const [metric, setMetric] = useState<DayMetric>('impressions')
  const days = postsByDay(posts, periodRange(period))
  const title = METRICS.find((m) => m.value === metric)!.title
  const best = days.reduce((top, day) => (day[metric] > top[metric] ? day : top), days[0]!)

  return (
    <section aria-labelledby="by-day" className="flex min-w-0 flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <h2 id="by-day" className="text-sm font-medium text-text-primary">{title}</h2>
        <div role="group" aria-label="Show" className="inline-flex rounded-md bg-surface-muted p-1">
          {METRICS.map((option) => (
            <button key={option.value} type="button" aria-pressed={metric === option.value} onClick={() => setMetric(option.value)}
              className={cn('rounded px-2.5 py-1 text-sm text-text-secondary transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring',
                metric === option.value && 'bg-surface-raised font-medium text-text-primary shadow-sm')}>
              {option.label}
            </button>
          ))}
        </div>
      </div>
      <div role="img" aria-label={best[metric] > 0 ? `${title}. The highest was ${formatNumber(best[metric])} on ${formatDate(best.date, 'MMMM d')}.` : `${title}. Nothing to show yet.`}>
        <ResponsiveContainer width="100%" height={220}>
          <BarChart data={days} margin={{ top: 4, right: 0, bottom: 0, left: 0 }} barCategoryGap={2}>
            <CartesianGrid stroke="var(--olli-color-border-subtle)" vertical={false} />
            <XAxis dataKey="date" tickFormatter={(date: string) => formatDate(date, 'MMM d')} fontSize={12} tickLine={false} axisLine={false}
              tick={{ fill: 'var(--olli-color-text-secondary)' }} minTickGap={32} />
            <YAxis allowDecimals={false} fontSize={12} width={40} tickLine={false} axisLine={false} tick={{ fill: 'var(--olli-color-text-secondary)' }}
              tickFormatter={(n: number) => new Intl.NumberFormat('en-US', { notation: 'compact' }).format(n)} />
            <Tooltip cursor={{ fill: 'var(--olli-color-surface-muted)' }} content={<DayTooltip metric={metric} />} />
            <Bar dataKey={metric} fill="var(--olli-color-fill-brand)" radius={[4, 4, 0, 0]} maxBarSize={24} isAnimationActive={false} />
          </BarChart>
        </ResponsiveContainer>
      </div>
    </section>
  )
}
