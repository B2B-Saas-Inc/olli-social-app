import { useState, useEffect } from 'react'
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query'
import toast from 'react-hot-toast'
import { CheckCircle, XCircle, Loader2 } from 'lucide-react'
import { adminApi } from '@/api/admin'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Button } from '@/components/ui/button'
import { Badge } from '@/components/ui/badge'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { Switch } from '@/components/ui/switch'
import type { AITestResult } from '@/types/admin'

const PROVIDERS = [
  { value: 'gemini', label: 'Google Gemini' },
  { value: 'anthropic', label: 'Anthropic Claude' },
  { value: 'openai', label: 'OpenAI GPT' },
]

export default function AIConfigPage() {
  const queryClient = useQueryClient()

  const { data: config, isLoading } = useQuery({
    queryKey: ['admin', 'ai_config'],
    queryFn: () => adminApi.getAIConfig(),
  })

  const [primaryProvider, setPrimaryProvider] = useState('')
  const [primaryModel, setPrimaryModel] = useState('')
  const [fallbackProvider, setFallbackProvider] = useState('')
  const [fallbackModel, setFallbackModel] = useState('')

  const { data: primaryModels = [], isFetching: primaryModelsFetching } = useQuery({
    queryKey: ['admin', 'ai_models', primaryProvider],
    queryFn: () => adminApi.getAIModels(primaryProvider),
    enabled: !!primaryProvider,
    staleTime: 5 * 60 * 1000,
  })

  const { data: fallbackModels = [], isFetching: fallbackModelsFetching } = useQuery({
    queryKey: ['admin', 'ai_models', fallbackProvider],
    queryFn: () => adminApi.getAIModels(fallbackProvider),
    enabled: !!fallbackProvider,
    staleTime: 5 * 60 * 1000,
  })
  const [fallbackEnabled, setFallbackEnabled] = useState(false)
  const [rateLimitRpm, setRateLimitRpm] = useState(60)
  const [rateLimitTpm, setRateLimitTpm] = useState(100000)
  const [isDirty, setIsDirty] = useState(false)
  const [testResult, setTestResult] = useState<AITestResult | null>(null)

  useEffect(() => {
    if (config) {
      setPrimaryProvider(config.primary_provider)
      setPrimaryModel(config.primary_model)
      setFallbackProvider(config.fallback_provider)
      setFallbackModel(config.fallback_model)
      setFallbackEnabled(config.fallback_enabled)
      setRateLimitRpm(config.rate_limit_rpm)
      setRateLimitTpm(config.rate_limit_tpm)
    }
  }, [config])

  const updateMut = useMutation({
    mutationFn: (data: Record<string, unknown>) => adminApi.updateAIConfig(data as any),
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['admin', 'ai_config'] })
      toast.success('AI configuration saved')
      setIsDirty(false)
    },
    onError: () => toast.error('Failed to save configuration'),
  })

  const testMut = useMutation({
    mutationFn: () => adminApi.testAIConfig(),
    onSuccess: (data) => {
      setTestResult(data)
      if (data.success) {
        toast.success(`Connection successful (${data.latency_ms}ms)`)
      } else {
        toast.error(`Connection failed: ${data.error}`)
      }
    },
    onError: () => toast.error('Test request failed'),
  })

  const handleSave = () => {
    updateMut.mutate({
      primary_provider: primaryProvider,
      primary_model: primaryModel,
      fallback_provider: fallbackProvider,
      fallback_model: fallbackModel,
      fallback_enabled: fallbackEnabled,
      rate_limit_rpm: rateLimitRpm,
      rate_limit_tpm: rateLimitTpm,
    })
  }

  const markDirty = () => setIsDirty(true)

  if (isLoading || !config) {
    return <div className="flex items-center justify-center h-64"><p className="text-muted-foreground">Loading AI config...</p></div>
  }

  const statusColor = config.status === 'healthy' ? 'bg-green-500' : config.status === 'not_configured' ? 'bg-gray-400' : 'bg-red-500'

  return (
    <div>
      <div className="flex items-center justify-between mb-6">
        <div className="flex items-center gap-3">
          <h1 className="text-2xl font-bold">AI Configuration</h1>
          <span className={`inline-block h-3 w-3 rounded-full ${statusColor}`} />
          <span className="text-sm text-muted-foreground capitalize">{config.status}</span>
        </div>
        {isDirty && <Badge variant="outline">Unsaved changes</Badge>}
      </div>

      <div className="grid gap-6 md:grid-cols-2 mb-6">
        <Card>
          <CardHeader>
            <CardTitle className="flex items-center justify-between">
              Primary Provider
              {config.primary_configured ? (
                <Badge variant="default" className="flex items-center gap-1"><CheckCircle className="h-3 w-3" /> Connected</Badge>
              ) : (
                <Badge variant="destructive" className="flex items-center gap-1"><XCircle className="h-3 w-3" /> Not Configured</Badge>
              )}
            </CardTitle>
          </CardHeader>
          <CardContent className="space-y-4">
            <div>
              <Label>Provider</Label>
              <Select value={primaryProvider} onValueChange={(v) => { setPrimaryProvider(v); setPrimaryModel(''); markDirty() }}>
                <SelectTrigger><SelectValue /></SelectTrigger>
                <SelectContent>
                  {PROVIDERS.map((p) => <SelectItem key={p.value} value={p.value}>{p.label}</SelectItem>)}
                </SelectContent>
              </Select>
            </div>
            <div>
              <Label>Model</Label>
              <Select value={primaryModel} onValueChange={(v) => { setPrimaryModel(v); markDirty() }} disabled={primaryModelsFetching}>
                <SelectTrigger>
                  {primaryModelsFetching ? <span className="text-muted-foreground text-sm">Loading models...</span> : <SelectValue placeholder="Select a model" />}
                </SelectTrigger>
                <SelectContent>
                  {primaryModels.map((m) => <SelectItem key={m} value={m}>{m}</SelectItem>)}
                </SelectContent>
              </Select>
            </div>
            <Button variant="outline" onClick={() => testMut.mutate()} disabled={testMut.isPending} className="w-full">
              {testMut.isPending ? <><Loader2 className="h-4 w-4 mr-1 animate-spin" /> Testing...</> : 'Test Connection'}
            </Button>
            {testResult && (
              <div className={`p-3 rounded-lg text-sm ${testResult.success ? 'bg-green-50 text-green-700 border border-green-200' : 'bg-red-50 text-red-700 border border-red-200'}`}>
                <p className="font-medium">{testResult.success ? 'Success' : 'Failed'} - {testResult.latency_ms}ms</p>
                {testResult.response_preview && <p className="mt-1 text-xs">{testResult.response_preview}</p>}
                {testResult.error && <p className="mt-1 text-xs">{testResult.error}</p>}
              </div>
            )}
          </CardContent>
        </Card>

        <Card>
          <CardHeader>
            <CardTitle className="flex items-center justify-between">
              Fallback Provider
              <div className="flex items-center gap-2">
                <Label htmlFor="fallback-toggle" className="text-sm font-normal">Enabled</Label>
                <Switch id="fallback-toggle" checked={fallbackEnabled} onCheckedChange={(v) => { setFallbackEnabled(v); markDirty() }} />
              </div>
            </CardTitle>
          </CardHeader>
          <CardContent className={`space-y-4 ${!fallbackEnabled ? 'opacity-50 pointer-events-none' : ''}`}>
            <div>
              <Label>Provider</Label>
              <Select value={fallbackProvider} onValueChange={(v) => { setFallbackProvider(v); setFallbackModel(''); markDirty() }}>
                <SelectTrigger><SelectValue /></SelectTrigger>
                <SelectContent>
                  {PROVIDERS.map((p) => <SelectItem key={p.value} value={p.value}>{p.label}</SelectItem>)}
                </SelectContent>
              </Select>
            </div>
            <div>
              <Label>Model</Label>
              <Select value={fallbackModel} onValueChange={(v) => { setFallbackModel(v); markDirty() }} disabled={fallbackModelsFetching}>
                <SelectTrigger>
                  {fallbackModelsFetching ? <span className="text-muted-foreground text-sm">Loading models...</span> : <SelectValue placeholder="Select a model" />}
                </SelectTrigger>
                <SelectContent>
                  {fallbackModels.map((m) => <SelectItem key={m} value={m}>{m}</SelectItem>)}
                </SelectContent>
              </Select>
            </div>
            <p className="text-xs text-muted-foreground">Fallback activates automatically when the primary provider fails.</p>
            {config.fallback_configured ? (
              <Badge variant="default" className="flex items-center gap-1 w-fit"><CheckCircle className="h-3 w-3" /> API Key Set</Badge>
            ) : (
              <Badge variant="destructive" className="flex items-center gap-1 w-fit"><XCircle className="h-3 w-3" /> Not Configured</Badge>
            )}
          </CardContent>
        </Card>
      </div>

      <Card className="mb-6">
        <CardHeader><CardTitle>Rate Limits</CardTitle></CardHeader>
        <CardContent>
          <div className="grid gap-4 md:grid-cols-2">
            <div>
              <Label>Requests Per Minute (RPM)</Label>
              <Input type="number" value={rateLimitRpm} onChange={(e) => { setRateLimitRpm(parseInt(e.target.value) || 0); markDirty() }} />
            </div>
            <div>
              <Label>Tokens Per Minute (TPM)</Label>
              <Input type="number" value={rateLimitTpm} onChange={(e) => { setRateLimitTpm(parseInt(e.target.value) || 0); markDirty() }} />
            </div>
          </div>
        </CardContent>
      </Card>

      <div className="flex justify-end">
        <Button onClick={handleSave} disabled={!isDirty || updateMut.isPending} size="lg">
          {updateMut.isPending ? 'Saving...' : 'Save Changes'}
        </Button>
      </div>
    </div>
  )
}

