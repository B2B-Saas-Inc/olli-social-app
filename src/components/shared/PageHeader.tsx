import { cn } from '@/lib/utils'

interface PageHeaderProps {
title: string
description?: string
action?: React.ReactNode
className?: string
}

export function PageHeader({ title, description, action, className }: PageHeaderProps) {
return (
<div className={cn('flex items-center justify-between mb-6', className)}>
<div>
<h1 className="text-2xl font-bold text-foreground">{title}</h1>
{description && (
<p className="mt-1 text-sm text-muted-foreground">{description}</p>
)}
</div>
{action && <div>{action}</div>}
</div>
)
}

