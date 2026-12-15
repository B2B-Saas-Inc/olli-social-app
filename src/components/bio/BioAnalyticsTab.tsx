import { useState } from 'react'
import { Area, AreaChart, CartesianGrid, ResponsiveContainer, Tooltip, XAxis, YAxis } from 'recharts'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { useBioAnalytics } from '@/hooks/useBioPage'
import { DEVICE_LABELS, percent, SOURCE_LABELS, type BioPage } from '@/lib/bioPages'
import { formatNumber } from '@/lib/utils'

const RANGES = [7, 30, 90, 180]
const countryName = (() => {
  try {
    const names = new Intl.DisplayNames(undefined, { type: 'region' })
    return (code: string | null) => (code ? names.of(code) ?? code : 'Unknown')
  } catch {
    return (code: string | null) => code ?? 'Unknown'
  }
})()

function Bars({ rows, label, total }: { rows: { name: string | null; count: number }[]; label: (name: string | null) => string; total: number }) {
  if (rows.length === 0) return <p className="text-sm text-muted-foreground">Nothing yet.</p>
  return (
    <ul className="space-y-2">
      {rows.map((row) => (
        <li key={row.name ?? 'unknown'} className="text-sm">
          <div className="mb-0.5 flex justify-between gap-2">
            <span className="truncate">{label(row.name)}</span>
            <span className="shrink-0 tabular-nums text-muted-foreground">{formatNumber(row.count)} · {percent(row.count, total)}</span>
          </div>
          <div className="h-1.5 rounded-full bg-muted" aria-hidden>
            <div className="h-full rounded-full bg-primary" style={{ width: percent(row.count, total) }} />
          </div>
        </li>
      ))}
    </ul>
  )
}

export function BioAnalyticsTab({ workspaceId, page }: { workspaceId: string; page: BioPage }) {
  const limit = page.limits.analytics_days
  const ranges = RANGES.filter((days) => limit === null || days <= limit)
  const [days, setDays] = useState(ranges.includes(30) ? 30 : (ranges[ranges.length - 1] ?? 7))
  const query = useBioAnalytics(workspaceId, days, true)
  const data = query.data

  return (
    <div className="space-y-4">
      <div className="flex items-center justify-between gap-3">
        <p className="text-sm text-muted-foreground">
          People only: robots and link checkers are left out. Olli keeps no addresses or cookies.
        </p>
        <Select value={String(days)} onValueChange={(v) => setDays(Number(v))}>
          <SelectTrigger className="w-40" aria-label="Time range"><SelectValue /></SelectTrigger>
          <SelectContent>{ranges.map((d) => <SelectItem key={d} value={String(d)}>Last {d} days</SelectItem>)}</SelectContent>
        </Select>
      </div>

      {query.isLoading || !data ? (
        <LoadingSpinner />
      ) : (
        <>
          <dl className="grid grid-cols-2 gap-3 lg:grid-cols-4">
            {[
              ['Views', formatNumber(data.totals.views)],
              ['Visitors', formatNumber(data.totals.visitors)],
              ['Clicks', formatNumber(data.totals.clicks)],
              ['Click rate', `${data.totals.click_rate}%`],
            ].map(([name, value]) => (
              <Card key={name}><CardContent className="p-4">
                <dt className="text-xs text-muted-foreground">{name}</dt>
                <dd className="mt-1 text-2xl font-bold tabular-nums">{value}</dd>
              </CardContent></Card>
            ))}
          </dl>
          <p className="-mt-2 text-xs text-muted-foreground">
            A visitor is counted once per day. Someone who comes back another day counts again.
          </p>

          <Card>
            <CardHeader><CardTitle className="text-base">Views and clicks</CardTitle></CardHeader>
            <CardContent>
              <div className="h-56" role="img" aria-label={`Views and clicks by day for the last ${data.days} days`}>
                <ResponsiveContainer width="100%" height="100%">
                  <AreaChart data={data.daily} margin={{ left: -16, right: 8, top: 4 }}>
                    <CartesianGrid strokeDasharray="3 3" vertical={false} />
                    <XAxis dataKey="date" tickFormatter={(d: string) => d.slice(5)} tick={{ fontSize: 11 }} minTickGap={24} />
                    <YAxis allowDecimals={false} tick={{ fontSize: 11 }} />
                    <Tooltip />
                    <Area type="monotone" dataKey="views" name="Views" stroke="#4F46E5" fill="#4F46E5" fillOpacity={0.15} />
                    <Area type="monotone" dataKey="clicks" name="Clicks" stroke="#059669" fill="#059669" fillOpacity={0.2} />
                  </AreaChart>
                </ResponsiveContainer>
              </div>
            </CardContent>
          </Card>

          <div className="grid gap-4 lg:grid-cols-2">
            <Card>
              <CardHeader><CardTitle className="text-base">Where visitors came from</CardTitle>
                <CardDescription>Instagram and TikTok often hide where a visit came from. Use each network's address from the Address tab to count them.</CardDescription></CardHeader>
              <CardContent><Bars rows={data.sources} total={data.totals.views} label={(n) => SOURCE_LABELS[n ?? ''] ?? n ?? 'Unknown'} /></CardContent>
            </Card>
            <Card>
              <CardHeader><CardTitle className="text-base">Countries</CardTitle></CardHeader>
              <CardContent><Bars rows={data.countries} total={data.totals.views} label={countryName} /></CardContent>
            </Card>
            <Card>
              <CardHeader><CardTitle className="text-base">Devices</CardTitle></CardHeader>
              <CardContent><Bars rows={data.devices} total={data.totals.views} label={(n) => DEVICE_LABELS[n ?? ''] ?? n ?? 'Other'} /></CardContent>
            </Card>
            <Card>
              <CardHeader><CardTitle className="text-base">Links</CardTitle></CardHeader>
              <CardContent>
                {data.links.length === 0 ? <p className="text-sm text-muted-foreground">No links yet.</p> : (
                  <ul className="space-y-2">
                    {data.links.map((link) => (
                      <li key={link.id} className="flex justify-between gap-3 text-sm">
                        <span className="truncate">{link.title}</span>
                        <span className="shrink-0 tabular-nums text-muted-foreground">{formatNumber(link.clicks)} clicks</span>
                      </li>
                    ))}
                  </ul>
                )}
              </CardContent>
            </Card>
          </div>
          {limit !== null && (
            <p className="text-xs text-muted-foreground">Your plan shows the last {limit} days. Team shows everything Olli keeps, up to 180 days.</p>
          )}
        </>
      )}
    </div>
  )
}
