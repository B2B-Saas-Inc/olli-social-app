import { useState, type ReactNode } from 'react'
import { ArrowDown, ArrowUp, ChevronsUpDown } from 'lucide-react'
import { nextSort, type SortDirection, type SortState } from '@/lib/sortRows'
import { cn } from '@/lib/utils'

export function useSort<K extends string>(key: K, direction: SortDirection = 'desc') {
  const [sort, setSort] = useState<SortState<K>>({ key, direction })
  return { sort, onSort: (next: K, first: SortDirection) => setSort((current) => nextSort(current, next, first)) }
}

/** A column header that sorts its table. Numbers start at the highest, names at A. */
export function SortableHeader<K extends string>({ column, sort, onSort, numeric = false, className, title, children }: {
  column: K
  sort: SortState<K>
  onSort: (key: K, first: SortDirection) => void
  numeric?: boolean
  className?: string
  title?: string
  children: ReactNode
}) {
  const active = sort.key === column
  const Icon = !active ? ChevronsUpDown : sort.direction === 'asc' ? ArrowUp : ArrowDown
  return (
    <th scope="col" title={title} aria-sort={active ? (sort.direction === 'asc' ? 'ascending' : 'descending') : undefined}
      className={cn('py-2 align-bottom font-medium', numeric && 'text-right', className)}>
      <button type="button" onClick={() => onSort(column, numeric ? 'desc' : 'asc')}
        className={cn(
          'group inline-flex items-center gap-1 whitespace-nowrap rounded align-bottom text-inherit hover:text-text-primary focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-ring',
          numeric && 'flex-row-reverse text-right', active && 'text-text-primary',
        )}>
        <span>{children}</span>
        <Icon aria-hidden className={cn('h-3.5 w-3.5 shrink-0', !active && 'opacity-40 group-hover:opacity-100')} />
      </button>
    </th>
  )
}
