import { ChevronLeft, ChevronRight } from 'lucide-react'
import { Button } from '@/components/ui/button'
import type { PaginationMeta } from '@/types'

interface PaginationProps {
meta: PaginationMeta | undefined
page: number
onPageChange: (page: number) => void
}

export function Pagination({ meta, page, onPageChange }: PaginationProps) {
if (!meta || meta.total_pages <= 1) return null

return (
<div className="flex items-center justify-between px-2 py-4">
<p className="text-sm text-muted-foreground">
Showing {((page - 1) * meta.per_page) + 1} to {Math.min(page * meta.per_page, meta.total_count)} of {meta.total_count} results
</p>
<div className="flex items-center gap-2">
<Button
variant="outline"
size="sm"
onClick={() => onPageChange(page - 1)}
disabled={page <= 1}
>
<ChevronLeft className="h-4 w-4" />
Previous
</Button>
<span className="text-sm text-muted-foreground">
Page {page} of {meta.total_pages}
</span>
<Button
variant="outline"
size="sm"
onClick={() => onPageChange(page + 1)}
disabled={page >= meta.total_pages}
>
Next
<ChevronRight className="h-4 w-4" />
</Button>
</div>
</div>
)
}

