import { type ClassValue, clsx } from 'clsx'
import { twMerge } from 'tailwind-merge'
import { format, formatDistanceToNow, parseISO } from 'date-fns'

export function cn(...inputs: ClassValue[]) {
return twMerge(clsx(inputs))
}

export function formatDate(dateString: string | null | undefined, fmt = 'MMM d, yyyy'): string {
if (!dateString) return '--'
try {
return format(parseISO(dateString), fmt)
} catch {
return '--'
}
}

export function formatDateTime(dateString: string | null | undefined): string {
return formatDate(dateString, 'MMM d, yyyy h:mm a')
}

export function formatRelative(dateString: string | null | undefined): string {
if (!dateString) return '--'
try {
return formatDistanceToNow(parseISO(dateString), { addSuffix: true })
} catch {
return '--'
}
}

export function formatCurrency(cents: number): string {
return new Intl.NumberFormat('en-US', {
style: 'currency',
currency: 'USD',
}).format(cents / 100)
}

export function formatNumber(num: number): string {
return new Intl.NumberFormat('en-US').format(num)
}

export function truncate(str: string, length: number): string {
if (str.length <= length) return str
return str.slice(0, length) + '...'
}

export function getInitials(name: string | null | undefined): string {
if (!name) return '?'
return name
.split(' ')
.map((n) => n[0])
.filter(Boolean)
.slice(0, 2)
.join('')
.toUpperCase()
}

// Platforms are told apart by their mark and name, not by colour. Platform brand
// colours stay inside the platform marks.
export function platformColor(_platform: string): string {
return 'bg-surface-muted text-text-primary'
}

export function statusColor(status: string): string {
switch (status) {
case 'publishing':
return 'bg-status-info-subtle text-status-info-text'
case 'failed':
return 'bg-status-negative-subtle text-status-negative-text'
case 'active':
case 'published':
case 'paid':
case 'resolved':
return 'bg-status-positive-subtle text-status-positive-text'
case 'draft':
case 'open':
return 'bg-status-warning-subtle text-status-warning-text'
case 'completed':
case 'closed':
return 'bg-status-info-subtle text-status-info-text'
case 'archived':
case 'cancelled':
case 'void':
return 'bg-surface-muted text-text-secondary'
case 'in_progress':
return 'bg-fill-selected text-text-primary'
case 'scheduled':
return 'bg-status-warning-subtle text-status-warning-text'
default:
return 'bg-surface-muted text-text-primary'
}
}

