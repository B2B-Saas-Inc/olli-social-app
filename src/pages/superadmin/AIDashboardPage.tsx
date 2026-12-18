import { useQuery } from '@tanstack/react-query'
import { useNavigate } from 'react-router-dom'
import { adminApi } from '@/api/admin'
import { apiErrorMessage } from '@/utils/apiError'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Table, TableBody, TableCell, TableHead, TableHeader, TableRow } from '@/components/ui/table'
import {
  LineChart, Line, BarChart, Bar, PieChart, Pie, Cell,
  XAxis, YAxis, CartesianGrid, Tooltip, Legend, ResponsiveContainer
} from 'recharts'

function formatCents(cents: number): string {
  return `$${(cents / 100).toFixed(2)}`
}

const COLORS = ['var(--olli-color-chart-1)', 'var(--olli-color-chart-3)', 'var(--olli-color-chart-7)', 'var(--olli-color-chart-9)', 'var(--olli-color-chart-1)', 'var(--olli-color-chart-5)', 'var(--olli-color-chart-8)', 'var(--olli-color-chart-4)']

export default function AIDashboardPage() {
  const navigate = useNavigate()

  const { data, isLoading, isError, error } = useQuery({
    queryKey: ['admin', 'ai_dashboard'],
    queryFn: () => adminApi.getAIDashboard(),
  })

  if (isLoading) {
    return <div className="flex items-center justify-center h-64"><p className="text-muted-foreground">Loading AI metrics...</p></div>
  }

  if (isError || !data) {
    return (
      <div className="flex items-center justify-center h-64 flex-col gap-2">
        <p className="text-muted-foreground">Failed to load AI dashboard.</p>
        <p className="text-xs text-muted-foreground">{apiErrorMessage(error, String(error))}</p>
      </div>
    )
  }

  const { summary, by_model, by_feature, top_workspaces, daily_trend } = data

  return (
    <div>
      <h1 className="text-2xl font-bold mb-6">AI Dashboard</h1>

      <div className="grid gap-4 md:grid-cols-4 mb-6">
        <Card>
          <CardContent className="p-4">
            <p className="text-sm text-muted-foreground">Total Tokens (Month)</p>
            <p className="text-2xl font-bold">{summary.total_tokens_this_month.toLocaleString()}</p>
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <p className="text-sm text-muted-foreground">Total Cost (Month)</p>
            <p className="text-2xl font-bold">{formatCents(summary.total_cost_cents_this_month)}</p>
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <p className="text-sm text-muted-foreground">Total Requests (Month)</p>
            <p className="text-2xl font-bold">{summary.total_requests_this_month.toLocaleString()}</p>
          </CardContent>
        </Card>
        <Card>
          <CardContent className="p-4">
            <p className="text-sm text-muted-foreground">Avg Tokens/Request</p>
            <p className="text-2xl font-bold">{summary.avg_tokens_per_request.toLocaleString()}</p>
          </CardContent>
        </Card>
      </div>

      <div className="grid gap-4 md:grid-cols-2 mb-6">
        <Card>
          <CardHeader><CardTitle>Usage Trend (30 days)</CardTitle></CardHeader>
          <CardContent>
            <ResponsiveContainer width="100%" height={300}>
              <LineChart data={daily_trend}>
                <CartesianGrid strokeDasharray="3 3" />
                <XAxis dataKey="date" tick={{ fontSize: 11 }} tickFormatter={(v) => v.slice(5)} />
                <YAxis yAxisId="left" tick={{ fontSize: 11 }} />
                <YAxis yAxisId="right" orientation="right" tick={{ fontSize: 11 }} tickFormatter={(v) => `$${(v / 100).toFixed(0)}`} />
                <Tooltip formatter={(value: number, name: string) => name === 'cost_cents' ? formatCents(value) : value.toLocaleString()} />
                <Legend />
                <Line yAxisId="left" type="monotone" dataKey="tokens" stroke="var(--olli-color-chart-1)" name="Tokens" strokeWidth={2} dot={false} />
                <Line yAxisId="right" type="monotone" dataKey="cost_cents" stroke="var(--olli-color-chart-3)" name="Cost" strokeWidth={2} dot={false} />
              </LineChart>
            </ResponsiveContainer>
          </CardContent>
        </Card>

        <Card>
          <CardHeader><CardTitle>Usage by Model</CardTitle></CardHeader>
          <CardContent>
            {by_model.length === 0 ? (
              <p className="text-sm text-muted-foreground">No data yet.</p>
            ) : (
              <ResponsiveContainer width="100%" height={300}>
                <PieChart>
                  <Pie data={by_model} dataKey="tokens" nameKey="model" cx="50%" cy="50%" outerRadius={100} label={(entry) => entry.model}>
                    {by_model.map((_, index) => (
                      <Cell key={`cell-${index}`} fill={COLORS[index % COLORS.length]} />
                    ))}
                  </Pie>
                  <Tooltip formatter={(value: number) => value.toLocaleString()} />
                  <Legend />
                </PieChart>
              </ResponsiveContainer>
            )}
          </CardContent>
        </Card>
      </div>

      <div className="grid gap-4 md:grid-cols-2 mb-6">
        <Card>
          <CardHeader><CardTitle>Usage by Feature</CardTitle></CardHeader>
          <CardContent>
            {by_feature.length === 0 ? (
              <p className="text-sm text-muted-foreground">No data yet.</p>
            ) : (
              <ResponsiveContainer width="100%" height={300}>
                <BarChart data={by_feature}>
                  <CartesianGrid strokeDasharray="3 3" />
                  <XAxis dataKey="feature" tick={{ fontSize: 11 }} />
                  <YAxis tick={{ fontSize: 11 }} />
                  <Tooltip formatter={(value: number, name: string) => name === 'cost_cents' ? formatCents(value) : value.toLocaleString()} />
                  <Legend />
                  <Bar dataKey="tokens" fill="var(--olli-color-chart-1)" name="Tokens" />
                  <Bar dataKey="cost_cents" fill="var(--olli-color-chart-3)" name="Cost (cents)" />
                </BarChart>
              </ResponsiveContainer>
            )}
          </CardContent>
        </Card>

        <Card>
          <CardHeader><CardTitle>Top Workspaces by AI Cost</CardTitle></CardHeader>
          <CardContent>
            <Table>
              <TableHeader>
                <TableRow>
                  <TableHead>Workspace</TableHead>
                  <TableHead className="text-right">Tokens</TableHead>
                  <TableHead className="text-right">Cost</TableHead>
                  <TableHead className="text-right">Requests</TableHead>
                </TableRow>
              </TableHeader>
              <TableBody>
                {top_workspaces.length === 0 ? (
                  <TableRow><TableCell colSpan={4} className="text-center text-muted-foreground">No data yet.</TableCell></TableRow>
                ) : (
                  top_workspaces.map((ws) => (
                    <TableRow key={ws.workspace_id} className="cursor-pointer hover:bg-muted/50" onClick={() => navigate(`/superadmin/workspaces/${ws.workspace_id}`)}>
                      <TableCell className="font-medium">{ws.workspace_name}</TableCell>
                      <TableCell className="text-right">{ws.tokens.toLocaleString()}</TableCell>
                      <TableCell className="text-right">{formatCents(ws.cost_cents)}</TableCell>
                      <TableCell className="text-right">{ws.requests}</TableCell>
                    </TableRow>
                  ))
                )}
              </TableBody>
            </Table>
          </CardContent>
        </Card>
      </div>
    </div>
  )
}

