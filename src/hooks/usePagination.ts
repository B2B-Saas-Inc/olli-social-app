import { useState, useCallback } from 'react'

interface UsePaginationOptions {
initialPage?: number
initialPerPage?: number
}

export function usePagination(options: UsePaginationOptions = {}) {
const [page, setPage] = useState(options.initialPage || 1)
const [perPage] = useState(options.initialPerPage || 25)

const nextPage = useCallback(() => setPage((p) => p + 1), [])
const prevPage = useCallback(() => setPage((p) => Math.max(1, p - 1)), [])
const goToPage = useCallback((p: number) => setPage(p), [])
const reset = useCallback(() => setPage(1), [])

return {
page,
perPage,
nextPage,
prevPage,
goToPage,
reset,
paginationParams: { page, per_page: perPage },
}
}

