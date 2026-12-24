export type SortDirection = 'asc' | 'desc'
export interface SortState<K extends string> { key: K; direction: SortDirection }
export type SortValue = string | number | null | undefined

/** Rows ordered by one column. A row with no reading goes last whichever way the column runs. */
export function sortRows<T>(rows: T[], valueOf: (row: T) => SortValue, direction: SortDirection): T[] {
  const sign = direction === 'asc' ? 1 : -1
  return rows
    .map((row, index) => ({ row, index, value: valueOf(row) }))
    .sort((a, b) => {
      if (a.value == null || b.value == null) return Number(a.value == null) - Number(b.value == null) || a.index - b.index
      const order = typeof a.value === 'number' && typeof b.value === 'number'
        ? a.value - b.value
        : String(a.value).localeCompare(String(b.value), undefined, { sensitivity: 'base' })
      return order * sign || a.index - b.index
    })
    .map(({ row }) => row)
}

/** The same column again turns the order round; a new column starts at its natural end. */
export function nextSort<K extends string>(current: SortState<K>, key: K, first: SortDirection): SortState<K> {
  if (current.key !== key) return { key, direction: first }
  return { key, direction: current.direction === 'asc' ? 'desc' : 'asc' }
}
