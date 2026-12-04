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

export function platformColor(platform: string): string {
switch (platform) {
case 'linkedin':
return 'bg-blue-100 text-blue-800'
case 'twitter':
return 'bg-sky-100 text-sky-800'
case 'facebook':
return 'bg-indigo-100 text-indigo-800'
case 'instagram':
return 'bg-pink-100 text-pink-800'
case 'slack':
return 'bg-purple-100 text-purple-800'
default:
return 'bg-gray-100 text-gray-800'
}
}

export function statusColor(status: string): string {
switch (status) {
case 'publishing':
return 'bg-blue-100 text-blue-800'
case 'failed':
return 'bg-red-100 text-red-800'
case 'active':
case 'published':
case 'paid':
case 'resolved':
return 'bg-green-100 text-green-800'
case 'draft':
case 'open':
return 'bg-yellow-100 text-yellow-800'
case 'completed':
case 'closed':
return 'bg-blue-100 text-blue-800'
case 'archived':
case 'cancelled':
case 'void':
return 'bg-gray-100 text-gray-600'
case 'in_progress':
return 'bg-indigo-100 text-indigo-800'
case 'scheduled':
return 'bg-orange-100 text-orange-800'
default:
return 'bg-gray-100 text-gray-800'
}
}

