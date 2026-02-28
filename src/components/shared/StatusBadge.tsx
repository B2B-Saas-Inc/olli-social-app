import { Badge } from '@/components/ui/badge'
import { cn, statusColor } from '@/lib/utils'

interface StatusBadgeProps {
status: string
className?: string
}

export function StatusBadge({ status, className }: StatusBadgeProps) {
return (
<Badge variant="secondary" className={cn(statusColor(status), 'border-0', className)}>
{status.replace(/_/g, ' ').replace(/\b\w/g, (l) => l.toUpperCase())}
</Badge>
)
}

