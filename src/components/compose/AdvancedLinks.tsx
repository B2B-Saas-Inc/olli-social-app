import { Braces, RotateCcw } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { DropdownMenu, DropdownMenuContent, DropdownMenuItem, DropdownMenuTrigger } from '@/components/ui/dropdown-menu'
import { Input } from '@/components/ui/input'
import { Switch } from '@/components/ui/switch'
import {
  effectiveUtm, emptyLinkChoice, findLinks, previewValues, SET_ON_PUBLISH, taggedUrl, unknownFields, UTM_HINTS, UTM_PARAMETERS,
  type LinkChoice, type PreviewContext, type ShortLinkSettings, type UtmParameter, type UtmSetting,
} from '@/lib/shortLinks'
import { PLATFORM_NAMES } from '@/lib/social'
import { cn } from '@/lib/utils'
import type { SocialPlatform } from '@/types'

interface Props {
  settings: ShortLinkSettings | null
  links: LinkChoice | undefined
  text: string
  /** The first network the post can go to, for the example link. */
  platform: SocialPlatform
  onChange: (links: LinkChoice) => void
  context: PreviewContext
}

/**
 * The Advanced tab: the workspace's UTM values for review, and this post's own
 * value for any parameter. Changes here apply to this post only.
 */
export function AdvancedLinks({ settings, links = emptyLinkChoice(), text, platform, onChange, context }: Props) {
  if (!settings?.enabled) {
    return <p className="text-sm text-muted-foreground">Short links aren’t switched on for Olli yet, so links go out as written with no UTM values.</p>
  }

  const own = links.utm ?? {}
  const shorten = links.shorten ?? settings.shorten_by_default
  const setOwn = (name: UtmParameter, value: UtmSetting | null) => {
    const next = { ...own }
    if (value) next[name] = value
    else delete next[name]
    const { utm: _dropped, ...rest } = links
    onChange(Object.keys(next).length > 0 ? { ...rest, utm: next } : rest)
  }
  const example = findLinks(text)[0]?.url ?? 'https://example.com/page'
  const values = previewValues(context, platform)
  const utm = effectiveUtm(settings, links)
  const noCampaign = !context.campaign && Object.values(utm).some((setting) => setting.value.includes('{campaign'))

  return (
    <div className="space-y-4">
      <label className="flex items-center justify-between gap-4 text-sm">
        <span>
          Shorten links in this post
          <span className="block text-xs text-muted-foreground">As {settings.host} links that add the UTM values below. Instagram captions don’t link.</span>
        </span>
        <Switch checked={shorten} onCheckedChange={(on) => onChange({ ...links, shorten: on })} aria-label="Shorten links in this post" />
      </label>

      <div className={cn('space-y-2', !shorten && 'opacity-50')}>
        <div>
          <h3 className="text-sm font-medium">UTM values</h3>
          <p className="text-xs text-muted-foreground">
            The workspace’s values are set by admins in Settings → Links. Change one here and it applies to this post only.
          </p>
        </div>
        <ul className="divide-y rounded-md border">
          {UTM_PARAMETERS.map((name) => {
            const workspace = settings.utm[name]
            const mine = own[name]
            const unknown = mine ? unknownFields(mine.value, settings.utm_fields) : []
            return (
              <li key={name} className="space-y-1.5 p-2.5">
                <div className="flex flex-wrap items-baseline justify-between gap-2">
                  <span>
                    <span className="font-mono text-xs font-medium">{name}</span>
                    <span className="ml-2 text-[11px] text-muted-foreground">{UTM_HINTS[name]}</span>
                  </span>
                  {mine ? (
                    <Button variant="ghost" size="sm" className="h-7" onClick={() => setOwn(name, null)}>
                      <RotateCcw className="mr-1 h-3 w-3" /> Use workspace value
                    </Button>
                  ) : (
                    <Button variant="ghost" size="sm" className="h-7" disabled={!shorten} onClick={() => setOwn(name, { ...workspace })}>
                      Change for this post
                    </Button>
                  )}
                </div>
                {mine ? (
                  <div className="space-y-1">
                    <div className="flex items-center gap-1">
                      <Input value={mine.value} maxLength={200} aria-label={`${name} for this post`} aria-invalid={unknown.length > 0}
                        onChange={(e) => setOwn(name, { ...mine, value: e.target.value })} className="h-8 font-mono text-xs" />
                      <DropdownMenu>
                        <DropdownMenuTrigger asChild>
                          <Button variant="outline" size="icon" className="h-8 w-8" aria-label={`Insert a field into ${name}`}><Braces className="h-4 w-4" /></Button>
                        </DropdownMenuTrigger>
                        <DropdownMenuContent align="end" className="max-w-xs">
                          {Object.entries(settings.utm_fields).map(([field, description]) => (
                            <DropdownMenuItem key={field} onSelect={() => setOwn(name, { ...mine, value: `${mine.value}{${field}}` })} className="flex-col items-start">
                              <span className="font-mono text-xs">{`{${field}}`}</span>
                              <span className="text-[11px] text-muted-foreground">{description}</span>
                            </DropdownMenuItem>
                          ))}
                        </DropdownMenuContent>
                      </DropdownMenu>
                      <label className="flex shrink-0 items-center gap-1.5 text-xs">
                        <Checkbox checked={mine.override} onCheckedChange={(on) => setOwn(name, { ...mine, override: on === true })} />
                        Replace
                      </label>
                    </div>
                    {unknown.length > 0 && <p className="text-xs text-destructive">Unknown {unknown.length === 1 ? 'field' : 'fields'}: {unknown.map((f) => `{${f}}`).join(', ')}</p>}
                    <p className="text-[11px] text-muted-foreground">Workspace value: <span className="font-mono">{workspace.value || '(left out)'}</span></p>
                  </div>
                ) : (
                  <p className="font-mono text-xs text-muted-foreground">
                    {workspace.value || <span className="font-sans italic">Left out</span>}
                    {workspace.override && workspace.value && <span className="ml-2 font-sans">· replaces a value already in the link</span>}
                  </p>
                )}
              </li>
            )
          })}
        </ul>
        <div className="rounded-md bg-muted/40 p-2.5 text-xs">
          <span className="font-medium">On {PLATFORM_NAMES[platform]}, {example} would go to:</span>
          <code className="mt-1 block break-all text-muted-foreground">{taggedUrl(example, utm, values)}</code>
          <span className="mt-1 block text-[11px] text-muted-foreground">
            “{SET_ON_PUBLISH}” is replaced with the real value when the post is sent.
            {noCampaign && ' No campaign is chosen, so the campaign is left out.'}
          </span>
        </div>
      </div>
    </div>
  )
}
