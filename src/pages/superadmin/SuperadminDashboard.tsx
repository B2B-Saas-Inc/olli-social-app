import { useQuery } from '@tanstack/react-query'
import { useNavigate } from 'react-router-dom'
import { Building2, Users, CreditCard, HelpCircle, Brain, DollarSign } from 'lucide-react'
import { adminApi } from '@/api/admin'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'

function formatCents(cents: number): string {
  return `$${(cents / 100).toFixed(2)}`
}

export default function SuperadminDashboard() {
  const navigate = useNavigate()

  const workspacesQ = useQuery({
    queryKey: ['admin', 'workspaces', { per_page: 1 }],
    queryFn: () => adminApi.listWorkspaces({ per_page: 1 }),
  })

  const usersQ = useQuery({
    queryKey: ['admin', 'users', { per_page: 1 }],
    queryFn: () => adminApi.listUsers({ per_page: 1 }),
  })

  const plansQ = useQuery({
    queryKey: ['admin', 'subscription_plans'],
    queryFn: () => adminApi.listPlans(),
  })

  const ticketsQ = useQuery({
    queryKey: ['admin', 'support_tickets', { status: 'open', per_page: 1 }],
    queryFn: () => adminApi.listSupportTickets({ status: 'open', per_page: 1 }),
  })

  const aiQ = useQuery({
    queryKey: ['admin', 'ai_dashboard'],
    queryFn: () => adminApi.getAIDashboard(),
  })

  const auditQ = useQuery({
    queryKey: ['admin', 'audit_logs', { per_page: 10 }],
    queryFn: () => adminApi.listAuditLogs({ per_page: 10 }),
  })

  const aiConfigQ = useQuery({
    queryKey: ['admin', 'ai_config'],
    queryFn: () => adminApi.getAIConfig(),
  })

  const stats = [
    {
      label: 'Total Workspaces',
      value: workspacesQ.data?.meta?.total_count ?? '--',
      icon: Building2,
      color: 'text-text-link bg-fill-selected',
      onClick: () => navigate('/superadmin/workspaces'),
    },
    {
      label: 'Total Users',
      value: usersQ.data?.meta?.total_count ?? '--',
      icon: Users,
      color: 'text-status-positive-text bg-status-positive-subtle',
      onClick: () => navigate('/superadmin/users'),
    },
    {
      label: 'Active Plans',
      value: plansQ.data?.filter((p: any) => p.active).length ?? '--',
      icon: CreditCard,
      color: 'text-status-info-text bg-status-info-subtle',
    },
    {
      label: 'Open Tickets',
      value: ticketsQ.data?.meta?.total_count ?? '--',
      icon: HelpCircle,
      color: 'text-status-warning-text bg-status-warning-subtle',
      onClick: () => navigate('/superadmin/support'),
    },
    {
      label: 'AI Tokens (Month)',
      value: aiQ.data?.summary?.total_tokens_this_month?.toLocaleString() ?? '--',
      icon: Brain,
      color: 'text-text-link bg-fill-selected',
      onClick: () => navigate('/superadmin/ai-dashboard'),
    },
    {
      label: 'AI Cost (Month)',
      value: aiQ.data?.summary ? formatCents(aiQ.data.summary.total_cost_cents_this_month) : '--',
      icon: DollarSign,
      color: 'text-status-positive-text bg-status-positive-subtle',
      onClick: () => navigate('/superadmin/ai-dashboard'),
    },
  ]

  const aiStatus = aiConfigQ.data?.status ?? 'unknown'
  const statusColor = aiStatus === 'healthy' ? 'bg-status-positive-fill' : aiStatus === 'degraded' ? 'bg-status-warning-icon' : 'bg-status-negative-fill'

  return (
    <div>
      <div className="flex items-center justify-between mb-6">
        <h1 className="text-2xl font-bold">Admin Dashboard</h1>
        <div className="flex items-center gap-2 text-sm text-muted-foreground">
          <span className={`inline-block h-2.5 w-2.5 rounded-full ${statusColor}`} />
          AI Provider: {aiStatus}
        </div>
      </div>

      <div className="grid gap-4 md:grid-cols-2 lg:grid-cols-3">
        {stats.map((stat) => (
          <Card
            key={stat.label}
            className={stat.onClick ? 'cursor-pointer hover:shadow-md transition-shadow' : ''}
            onClick={stat.onClick}
          >
            <CardContent className="p-6">
              <div className="flex items-center justify-between">
                <div>
                  <p className="text-sm font-medium text-muted-foreground">{stat.label}</p>
                  <p className="text-3xl font-bold mt-1">{stat.value}</p>
                </div>
                <div className={`flex h-12 w-12 items-center justify-center rounded-lg ${stat.color}`}>
                  <stat.icon className="h-6 w-6" />
                </div>
              </div>
            </CardContent>
          </Card>
        ))}
      </div>

      <div className="mt-8">
        <Card>
          <CardHeader>
            <CardTitle>Recent Admin Activity</CardTitle>
          </CardHeader>
          <CardContent>
            {auditQ.isLoading ? (
              <p className="text-sm text-muted-foreground">Loading...</p>
            ) : (auditQ.data?.logs?.length ?? 0) === 0 ? (
              <p className="text-sm text-muted-foreground">No recent activity.</p>
            ) : (
              <div className="space-y-3">
                {auditQ.data?.logs?.map((log: any) => (
                  <div key={log.id} className="flex items-start justify-between border-b border-border pb-3 last:border-0">
                    <div>
                      <p className="text-sm font-medium">
                        {log.admin_name || log.admin_email || 'Admin'}{' '}
                        <span className="text-muted-foreground font-normal">{log.action.replace(/_/g, ' ')}</span>
                      </p>
                      <p className="text-xs text-muted-foreground">
                        {log.resource_type} {log.resource_id ? `#${String(log.resource_id).slice(0, 8)}` : ''}
                      </p>
                    </div>
                    <span className="text-xs text-muted-foreground whitespace-nowrap">
                      {new Date(log.created_at).toLocaleDateString()}
                    </span>
                  </div>
                ))}
              </div>
            )}
          </CardContent>
        </Card>
      </div>
    </div>
  )
}

