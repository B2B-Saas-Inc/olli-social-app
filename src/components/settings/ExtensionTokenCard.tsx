import { useState } from 'react'
import toast from 'react-hot-toast'
import { Chrome, Copy, Eye, EyeOff, RefreshCw, Trash2, CheckCircle, XCircle } from 'lucide-react'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { useExtensionToken } from '@/hooks/useAnalytics'
import { formatRelative } from '@/lib/utils'

// Set once the extension has a store listing.
const EXTENSION_URL = (import.meta as unknown as { env: Record<string, string | undefined> }).env.VITE_CHROME_EXTENSION_URL

export function ExtensionTokenCard() {
  const { token, issuedToken, isLoading, generate, isGenerating, revoke, isRevoking } =
    useExtensionToken()
  const [revealed, setRevealed] = useState(false)

  const maskedToken = issuedToken
    ? `${issuedToken.slice(0, 8)}${'*'.repeat(24)}${issuedToken.slice(-4)}`
    : null

  const displayToken = revealed ? issuedToken : maskedToken

  const handleCopy = async () => {
    if (!issuedToken) return
    try {
      await navigator.clipboard.writeText(issuedToken)
      toast.success('Token copied to clipboard')
    } catch {
      toast.error('Failed to copy token')
    }
  }

  const handleGenerate = () => {
    generate(undefined, {
      onSuccess: () => toast.success('New extension token generated'),
      onError: () => toast.error('Failed to generate token'),
    })
  }

  const handleRevoke = () => {
    revoke(undefined, {
      onSuccess: () => {
        toast.success('Extension token revoked')
        setRevealed(false)
      },
      onError: () => toast.error('Failed to revoke token'),
    })
  }

  // The extension touches the token as soon as it connects, so a token that was
  // never used is not connected yet.
  const isConnected = !!token?.last_used_at

  return (
    <Card>
      <CardHeader>
        <div className="flex items-center gap-3">
          <div className="flex h-10 w-10 items-center justify-center rounded-lg bg-status-info-subtle text-status-info-text">
            <Chrome className="h-5 w-5" />
          </div>
          <div className="flex-1">
            <CardTitle className="text-base">Chrome Extension</CardTitle>
            <p className="text-sm text-muted-foreground mt-0.5">
              Clip pages to your team's feed, and sync your LinkedIn analytics
            </p>
          </div>
          {token ? (
            isConnected ? (
              <Badge variant="secondary" className="bg-status-positive-subtle text-status-positive-text">
                <CheckCircle className="mr-1 h-3 w-3" /> Connected
              </Badge>
            ) : (
              <Badge variant="secondary" className="bg-status-warning-subtle text-status-warning-text">
                <XCircle className="mr-1 h-3 w-3" /> Not connected
              </Badge>
            )
          ) : null}
        </div>
      </CardHeader>
      <CardContent className="space-y-4">
        <p className="text-sm text-muted-foreground">
          Install the Olli Chrome extension and paste your token into it. Then right-click any page,
          selection or image to clip it to the feed, or open your LinkedIn analytics to sync them.
          Your token only acts as you, in this workspace.
        </p>

        {token ? (
          <>
            {/* Token display */}
            {issuedToken ? (
              <div className="space-y-2">
                <div className="flex items-center gap-2">
                  <div className="flex-1 rounded-md border bg-muted/50 px-3 py-2 font-mono text-sm">
                    {displayToken}
                  </div>
                  <Button
                    variant="outline"
                    size="icon"
                    onClick={() => setRevealed(!revealed)}
                    title={revealed ? 'Hide token' : 'Reveal token'}
                  >
                    {revealed ? <EyeOff className="h-4 w-4" /> : <Eye className="h-4 w-4" />}
                  </Button>
                  <Button
                    variant="outline"
                    size="icon"
                    onClick={handleCopy}
                    title="Copy token"
                  >
                    <Copy className="h-4 w-4" />
                  </Button>
                </div>
                <p className="text-xs text-muted-foreground">
                  Copy it now. It is not shown again.
                </p>
              </div>
            ) : (
              <p className="text-sm text-muted-foreground">
                A token is active. It was shown once, when it was generated; regenerate to get a new
                one.
              </p>
            )}

            {/* Connection status */}
            <div className="text-xs text-muted-foreground">
              {isConnected
                ? `Last seen ${formatRelative(token.last_used_at as string)}`
                : 'Waiting for the extension to connect'}
            </div>

            {/* Actions */}
            <div className="flex items-center gap-2">
              <Button
                variant="outline"
                size="sm"
                onClick={handleGenerate}
                disabled={isGenerating}
              >
                <RefreshCw className="mr-1 h-3 w-3" />
                {isGenerating ? 'Generating...' : 'Regenerate Token'}
              </Button>
              <Button
                variant="outline"
                size="sm"
                onClick={handleRevoke}
                disabled={isRevoking}
                className="text-destructive hover:text-destructive"
              >
                <Trash2 className="mr-1 h-3 w-3" />
                {isRevoking ? 'Revoking...' : 'Revoke'}
              </Button>
            </div>
          </>
        ) : (
          <Button onClick={handleGenerate} disabled={isGenerating || isLoading}>
            {isGenerating ? 'Generating...' : 'Generate Extension Token'}
          </Button>
        )}

        {EXTENSION_URL ? (
          <a
            href={EXTENSION_URL}
            target="_blank"
            rel="noopener noreferrer"
            className="inline-flex items-center gap-1.5 text-sm text-primary hover:underline"
          >
            <Chrome className="h-3.5 w-3.5" />
            Get the Chrome Extension
          </a>
        ) : (
          <p className="text-sm text-muted-foreground">Ask your workspace admin for the extension package.</p>
        )}
      </CardContent>
    </Card>
  )
}
