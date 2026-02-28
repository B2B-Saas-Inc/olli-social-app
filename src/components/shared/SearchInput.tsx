import { Search } from 'lucide-react'
import { Input } from '@/components/ui/input'
import { useDebounce } from '@/hooks/useDebounce'
import { useState, useEffect } from 'react'

interface SearchInputProps {
placeholder?: string
onSearch: (value: string) => void
className?: string
}

export function SearchInput({ placeholder = 'Search...', onSearch, className }: SearchInputProps) {
const [value, setValue] = useState('')
const debouncedValue = useDebounce(value, 300)

useEffect(() => {
onSearch(debouncedValue)
}, [debouncedValue, onSearch])

return (
<div className={`relative ${className || ''}`}>
<Search className="absolute left-3 top-1/2 h-4 w-4 -translate-y-1/2 text-muted-foreground" />
<Input
placeholder={placeholder}
value={value}
onChange={(e) => setValue(e.target.value)}
className="pl-9"
/>
</div>
)
}

