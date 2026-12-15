import { Copy } from 'lucide-react'
import toast from 'react-hot-toast'
import type { ShortLinkDomain } from '@/api/shortLinks'
import { Button } from '@/components/ui/button'

export const DOMAIN_STATUS: Record<ShortLinkDomain['status'], { label: string; tone: string }> = {
  pending_dns: { label: 'Waiting for DNS', tone: 'bg-status-warning-subtle text-status-warning-text' },
  pending_certificate: { label: 'Issuing certificate', tone: 'bg-status-info-subtle text-status-info-text' },
  active: { label: 'Ready', tone: 'bg-status-positive-subtle text-status-positive-text' },
  failed: { label: 'Not found', tone: 'bg-status-negative-subtle text-status-negative-text' },
  retired: { label: 'Removed', tone: '' },
}

/** The DNS records a domain waits for, and why it is not ready yet. */
export function DomainRecords({ domain }: { domain: ShortLinkDomain }) {
  return (
    <>
      <p className="text-xs text-muted-foreground">Add these records where your DNS is managed. Olli checks every 10 minutes and issues the certificate once both are found.</p>
      <table className="w-full text-xs">
        <thead><tr className="text-left text-muted-foreground"><th className="pr-2 font-medium">Type</th><th className="pr-2 font-medium">Name</th><th className="font-medium">Value</th></tr></thead>
        <tbody>
          {domain.records.map((record) => (
            <tr key={record.type} className="align-top">
              <td className="pr-2 py-1 font-mono">{record.type}</td>
              <td className="pr-2 py-1 font-mono break-all">{record.name}</td>
              <td className="py-1 font-mono break-all">
                {record.value}
                <Button size="icon" variant="ghost" className="ml-1 h-5 w-5" aria-label={`Copy the ${record.type} value`}
                  onClick={() => navigator.clipboard.writeText(record.value).then(() => toast.success('Copied.'))}>
                  <Copy className="h-3 w-3" />
                </Button>
              </td>
            </tr>
          ))}
        </tbody>
      </table>
      {domain.last_error && <p className="text-xs text-muted-foreground">{domain.last_error}</p>}
    </>
  )
}
