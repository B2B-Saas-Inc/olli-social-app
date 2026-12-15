import { cn } from '@/lib/utils'

interface PageHeaderProps {
  title: string
  /** The sentence of live state under the title (spec 4.4), or a fixed line where a page has none yet. */
  description?: React.ReactNode
  action?: React.ReactNode
  className?: string
}

// Title, state sentence and header actions. The actions wrap under the title
// on a narrow screen instead of being clipped.
export function PageHeader({ title, description, action, className }: PageHeaderProps) {
  return (
    <header className={cn('mb-8 flex flex-wrap items-start justify-between gap-4', className)}>
      <div className="min-w-0">
        <h1 className="text-3xl font-semibold text-text-primary">{title}</h1>
        {description && <p className="mt-1 max-w-[560px] text-text-secondary">{description}</p>}
      </div>
      {action && <div className="flex flex-wrap items-center gap-2">{action}</div>}
    </header>
  )
}
