// Fetches every page of a paginated list and joins them in order. The API caps
// a page at 100 rows, so a view that must show everything in a range (the
// calendar) cannot rely on one large page. Stops at maxPages as a safeguard.
export const PAGE_SIZE = 100
export const MAX_PAGES = 50

export interface Page<T> {
  items: T[]
  meta?: { page: number; total_pages: number }
}

export async function allPages<T>(
  fetchPage: (page: number, perPage: number) => Promise<Page<T>>,
  { perPage = PAGE_SIZE, maxPages = MAX_PAGES }: { perPage?: number; maxPages?: number } = {},
): Promise<T[]> {
  const items: T[] = []
  for (let page = 1; page <= maxPages; page += 1) {
    const result = await fetchPage(page, perPage)
    items.push(...result.items)
    const totalPages = result.meta?.total_pages ?? 1
    if (page >= totalPages || result.items.length === 0) break
  }
  return items
}
