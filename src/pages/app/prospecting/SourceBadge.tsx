import { Badge } from '@/components/ui/badge'
import { Linkedin, Twitter, Facebook, Instagram, Search, Globe, ArrowRight } from 'lucide-react'
import { cn } from '@/lib/utils'

const SOURCE_CONFIG: Record<string, { label: string; className: string; icon: React.ElementType }> = {
  linkedin: {
    label: 'LinkedIn',
    className: 'bg-[#0077B5]/10 text-[#0077B5] border-[#0077B5]/20 hover:bg-[#0077B5]/15',
    icon: Linkedin,
  },
  twitter: {
    label: 'X / Twitter',
    className: 'bg-neutral-900/10 text-neutral-900 border-neutral-900/20 hover:bg-neutral-900/15',
    icon: Twitter,
  },
  facebook: {
    label: 'Facebook',
    className: 'bg-[#1877F2]/10 text-[#1877F2] border-[#1877F2]/20 hover:bg-[#1877F2]/15',
    icon: Facebook,
  },
  instagram: {
    label: 'Instagram',
    className: 'bg-[#E4405F]/10 text-[#E4405F] border-[#E4405F]/20 hover:bg-[#E4405F]/15',
    icon: Instagram,
  },
  google: {
    label: 'Google',
    className: 'bg-gray-100 text-gray-600 border-gray-200 hover:bg-gray-150',
    icon: Search,
  },
  direct: {
    label: 'Direct',
    className: 'bg-gray-100 text-gray-500 border-gray-200 hover:bg-gray-150',
    icon: ArrowRight,
  },
  other: {
    label: 'Other',
    className: 'bg-gray-100 text-gray-500 border-gray-200 hover:bg-gray-150',
    icon: Globe,
  },
}

interface SourceBadgeProps {
  source: string | null
  className?: string
}

export function SourceBadge({ source, className }: SourceBadgeProps) {
  const config = SOURCE_CONFIG[source || 'other'] || SOURCE_CONFIG.other
  const Icon = config.icon

  return (
    <Badge
      variant="outline"
      className={cn('gap-1 font-medium', config.className, className)}
    >
      <Icon className="h-3 w-3" />
      {config.label}
    </Badge>
  )
}
