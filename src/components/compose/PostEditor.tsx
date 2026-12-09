import { Link } from 'react-router-dom'
import { AlertCircle, CheckCircle2, Copy, Info, RotateCcw, Save, Undo2 } from 'lucide-react'
import { MediaAttachment } from '@/components/compose/MediaAttachment'
import { MediaSizeChoice } from '@/components/compose/MediaSizeChoice'
import { YoutubeOptions } from './YoutubeOptions'
import { ThreadEditor } from '@/components/compose/ThreadEditor'
import { MentionTextarea } from '@/components/compose/MentionTextarea'
import { TagPreview } from '@/components/compose/TagPreview'
import { LinksRow } from '@/components/compose/LinksRow'
import { AdvancedLinks } from '@/components/compose/AdvancedLinks'
import { Button } from '@/components/ui/button'
import { Card, CardContent, CardHeader, CardTitle } from '@/components/ui/card'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { Textarea } from '@/components/ui/textarea'
import {
  youtubeProblems, type Version, followOriginal, OLLI_SIGNOFF, hasText, isCustomized, problemsFor, requirementsFor, resolvePost,
  sentLength, setPlatformMedia, setPlatformPosts, type ComposerState, type Requirement,
} from '@/lib/composer'
import { displayText } from '@/lib/mentions'
import { knownShortLinkSettings, type LinkChoice } from '@/lib/shortLinks'
import { PLATFORM_NAMES, PLATFORM_TEXT_LIMITS } from '@/lib/social'
import { cn } from '@/lib/utils'
import { BILLING_PATH } from '@/utils/subscription'
import type { SocialPlatform } from '@/types'

export type EditorTab = 'original' | 'advanced' | SocialPlatform

export type DraftStatus = 'unsaved' | 'saving' | 'saved' | 'failed'

interface Props {
  workspaceId: string
  state: ComposerState
  onChange: (update: (current: ComposerState) => ComposerState) => void
  /** Networks this person has a working connection to. */
  platforms: SocialPlatform[]
  youtubeVisibilities: string[]
  accountsLoaded: boolean
  tab: EditorTab
  onTabChange: (tab: EditorTab) => void
  draftStatus: DraftStatus
  onSaveDraft: () => void
  onCopy: () => void
  onClear: () => void
  /** The plan adds OLLI_SIGNOFF to every post. */
  signoff?: boolean
}

export function PostEditor({
  workspaceId, state, onChange, platforms, youtubeVisibilities, accountsLoaded, tab, onTabChange,
  draftStatus, onSaveDraft, onCopy, onClear, signoff = false,
}: Props) {
  const started = hasText(state) || !!state.media
  const empty = !started && Object.keys(state.versions).length === 0

  return (
    <Card>
      <CardHeader className="pb-3">
        <CardTitle className="text-base">Content Editor</CardTitle>
      </CardHeader>
      <CardContent className="space-y-3">
        <Tabs value={tab} onValueChange={(value) => onTabChange(value as EditorTab)}>
          <TabsList className="h-auto flex-wrap justify-start">
            <TabsTrigger value="original">Original</TabsTrigger>
            {platforms.map((platform) => {
              const { posts, media } = resolvePost(state, platform)
              const count = problemsFor(platform, posts, media, state.links, signoff).length + (platform === 'youtube' ? youtubeProblems(state.versions.youtube).length : 0)
              return (
                <TabsTrigger key={platform} value={platform} className="gap-1.5">
                  {started && (count > 0
                    ? <AlertCircle className="h-3.5 w-3.5 text-destructive" aria-hidden="true" />
                    : <CheckCircle2 className="h-3.5 w-3.5 text-emerald-600" aria-hidden="true" />)}
                  {PLATFORM_NAMES[platform]}
                  {started && <span className="sr-only">{count > 0 ? ', needs changes' : ', ready'}</span>}
                  {platform === 'twitter' && posts.length > 1 && <span className="text-xs text-muted-foreground">({posts.length})</span>}
                  {isCustomized(state, platform) && <span className="rounded bg-primary/10 px-1 text-[11px] font-medium text-primary">Edited</span>}
                </TabsTrigger>
              )
            })}
            <TabsTrigger value="advanced" className="gap-1.5">
              Advanced
              {state.links?.utm && <span className="rounded bg-primary/10 px-1 text-[11px] font-medium text-primary">Edited</span>}
            </TabsTrigger>
          </TabsList>

          <TabsContent value="original" className="mt-3 space-y-3">
            <p className="text-xs text-muted-foreground">
              What you write here goes to every network. Editing a network's tab changes only that network.
              Type @ to tag a person or company.
            </p>
            <MentionTextarea
              value={state.text}
              aria-label="Original post"
              onChange={(text) => onChange((current) => ({ ...current, text }))}
              placeholder="Write your post..."
              className="min-h-[220px]"
            />
            <p className="text-xs text-muted-foreground">{[...displayText(state.text)].length.toLocaleString()} characters</p>
            <LinksRow platform={null} posts={[state.text]} settings={knownShortLinkSettings()} links={state.links} onChange={(links) => onChange(setLinks(links))} />
            {signoff && (
              <p className="text-xs text-muted-foreground">
                Posts on the Free plan end with “{OLLI_SIGNOFF}”.{' '}
                <Link to={BILLING_PATH} className="text-primary underline">Upgrade to remove it.</Link>
              </p>
            )}
            <MediaAttachment
              workspaceId={workspaceId}
              value={state.media}
              onChange={(media) => onChange((current) => ({ ...current, media, fitSizes: undefined }))}
            />
            <MediaSizeChoice state={state} onChange={onChange} />

            {accountsLoaded && platforms.length === 0 && (
              <p className="text-sm text-muted-foreground">
                Connect an account to see how your post fits each network.{' '}
                <Link to="/settings?tab=integrations" className="text-primary underline">Connect one in Settings.</Link>
              </p>
            )}
            {platforms.length > 0 && started && (
              <div className="space-y-1 border-t pt-3">
                <h3 className="text-sm font-medium">How it fits each network</h3>
                <ul>
                  {platforms.map((platform) => (
                    <PlatformSummary key={platform} platform={platform} state={state} signoff={signoff} onOpen={() => onTabChange(platform)} />
                  ))}
                </ul>
              </div>
            )}
          </TabsContent>

          <TabsContent value="advanced" className="mt-3">
            <AdvancedLinks settings={knownShortLinkSettings()} links={state.links} text={state.text} platform={platforms[0] ?? 'linkedin'}
              onChange={(links) => onChange(setLinks(links))} />
          </TabsContent>

          {platforms.map((platform) => (
            <TabsContent key={platform} value={platform} className="mt-3 space-y-3">
              <PlatformEditor youtubeVisibilities={youtubeVisibilities} workspaceId={workspaceId} platform={platform} state={state} onChange={onChange} signoff={signoff} />
            </TabsContent>
          ))}
        </Tabs>

        <div className="flex flex-wrap items-center justify-end gap-2 border-t pt-3">
          <span className="mr-auto text-xs text-muted-foreground" role="status">
            {draftStatus === 'saving' && 'Saving draft...'}
            {draftStatus === 'saved' && 'Draft saved. Changes save as you type.'}
            {draftStatus === 'failed' && <span className="text-destructive">The latest changes were not saved.</span>}
          </span>
          {(draftStatus === 'unsaved' || draftStatus === 'failed') && (
            <Button variant="outline" size="sm" onClick={onSaveDraft} disabled={!hasText(state)}>
              <Save className="mr-1 h-3.5 w-3.5" /> Save draft
            </Button>
          )}
          <Button variant="ghost" size="sm" onClick={onClear} disabled={empty}>
            <RotateCcw className="mr-1 h-3.5 w-3.5" /> Clear
          </Button>
          <Button variant="ghost" size="sm" onClick={onCopy} disabled={tab === 'original' ? !state.text : !hasText(state)}>
            <Copy className="mr-1 h-3.5 w-3.5" /> Copy
          </Button>
        </div>
      </CardContent>
    </Card>
  )
}

function PlatformSummary({ platform, state, signoff, onOpen }: { platform: SocialPlatform; state: ComposerState; signoff: boolean; onOpen: () => void }) {
  const { posts, media } = resolvePost(state, platform)
  const requirements = requirementsFor(platform, posts, media, state.links, signoff)
  const problems = requirements.filter((r) => r.status === 'problem')
  const summary = problems.length > 0
    ? problems.map((r) => r.detail).join(' ')
    : requirements.filter((r) => r.label !== 'Media').map((r) => r.detail).join(' ')

  return (
    <li>
      <button type="button" onClick={onOpen} className="flex w-full items-start gap-2 rounded-md px-2 py-1.5 text-left text-sm hover:bg-accent">
        {problems.length > 0
          ? <AlertCircle className="mt-0.5 h-4 w-4 shrink-0 text-destructive" aria-hidden="true" />
          : <CheckCircle2 className="mt-0.5 h-4 w-4 shrink-0 text-emerald-600" aria-hidden="true" />}
        <span className="sr-only">{problems.length > 0 ? 'Needs changes: ' : 'Ready: '}</span>
        <span className="w-24 shrink-0 font-medium">{PLATFORM_NAMES[platform]}</span>
        <span className={cn('min-w-0', problems.length > 0 ? 'text-destructive' : 'text-muted-foreground')}>{summary}</span>
      </button>
    </li>
  )
}

function PlatformEditor({ workspaceId, platform, state, onChange, youtubeVisibilities, signoff }: {
  youtubeVisibilities: string[]
  signoff: boolean
  workspaceId: string
  platform: SocialPlatform
  state: ComposerState
  onChange: Props['onChange']
}) {
  const name = PLATFORM_NAMES[platform]
  const { posts, media, customText, customMedia } = resolvePost(state, platform)
  const text = posts[0] ?? ''
  const limit = PLATFORM_TEXT_LIMITS[platform]
  const length = sentLength(platform, text, state.links, signoff)
  const edited = customText || customMedia
  const changeYoutube = (patch: Partial<Version>) => onChange(current => ({ ...current, versions: { ...current.versions, youtube: { ...current.versions.youtube, ...patch } } }))

  return (
    <>
      <div className="flex min-h-9 flex-wrap items-center justify-between gap-2">
        <p className="text-xs text-muted-foreground">
          {edited
            ? `Customized for ${name}. ${customText && customMedia ? 'Changes to the original no longer apply here.' : customText ? 'The text no longer follows the original.' : 'The attachment no longer follows the original.'}`
            : `Follows the original. Anything you change here applies to ${name} only.`}
        </p>
        {edited && platform !== 'youtube' && (
          <Button variant="ghost" size="sm" onClick={() => onChange((current) => followOriginal(current, platform))}>
            <Undo2 className="mr-1 h-3.5 w-3.5" /> Use original
          </Button>
        )}
      </div>

      {platform === 'youtube' && <label className="block text-sm">YouTube title
        <input className="block w-full rounded border p-2" value={state.versions.youtube?.title ?? ''} onChange={e => changeYoutube({ title: e.target.value })} />
      </label>}
      {platform === 'twitter' ? (
        <ThreadEditor posts={posts} onChange={(next) => onChange((current) => setPlatformPosts(current, platform, next))} />
      ) : (
        <>
          {platform === 'youtube' && <div className="flex items-center justify-between"><span className="text-sm">Description</span>
            {customText && <Button type="button" variant="ghost" size="sm" onClick={() => changeYoutube({ text: undefined, replies: undefined })}>Use shared copy</Button>}
          </div>}
          <MentionTextarea
            value={text}
            aria-label={platform === 'youtube' ? 'YouTube description' : `${name} post`}
            aria-invalid={length > limit}
            onChange={(next) => onChange((current) => setPlatformPosts(current, platform, [next]))}
            placeholder={`Write your ${name} post...`}
            className="min-h-[220px]"
          />
          <p className={cn('text-xs tabular-nums', length > limit ? 'font-medium text-destructive' : 'text-muted-foreground')}>
            {length.toLocaleString()} / {limit.toLocaleString()} {platform === 'youtube' ? 'bytes' : 'characters'}
          </p>
          <TagPreview platform={platform} text={text} />
        </>
      )}
      <LinksRow platform={platform} posts={posts} settings={knownShortLinkSettings()} links={state.links} onChange={(links) => onChange(setLinks(links))} />

      <MediaAttachment
        workspaceId={workspaceId}
        value={media}
        onChange={(next) => onChange((current) => setPlatformMedia(current, platform, next))}
      />
      <MediaSizeChoice state={state} platform={platform} onChange={onChange} />

      {platform === 'youtube' && <YoutubeOptions workspaceId={workspaceId} value={state.versions.youtube ?? {}} change={changeYoutube} visibilities={youtubeVisibilities} />}
      {['threads', 'bluesky'].includes(platform) && media && !media.type?.startsWith('video/') && (
        <label className="block text-sm">Image description (alt text)
          <Textarea maxLength={1000} value={state.versions[platform]?.altText ?? ''} onChange={(event) => {
            const altText = event.target.value
            onChange((current) => ({ ...current, versions: { ...current.versions, [platform]: { ...current.versions[platform], altText } } }))
          }} />
        </label>
      )}
      <div className="space-y-1 border-t pt-3">
        <h3 className="text-sm font-medium">{name} requirements</h3>
        <ul className="space-y-1" aria-live="polite">
          {requirementsFor(platform, posts, media, state.links, signoff).map((requirement) => (
            <RequirementRow key={requirement.label + requirement.detail} requirement={requirement} />
          ))}
        </ul>
        {platform === 'twitter' && posts.length > 1 && (
          <p className="text-xs text-muted-foreground">
            The attachment goes on the first post. X charges per post, so each reply counts.
          </p>
        )}
      </div>
    </>
  )
}

const setLinks = (links: LinkChoice) => (current: ComposerState): ComposerState => ({ ...current, links })

function RequirementRow({ requirement }: { requirement: Requirement }) {
  const Icon = requirement.status === 'ok' ? CheckCircle2 : requirement.status === 'note' ? Info : AlertCircle
  return (
    <li className="flex items-start gap-2 text-sm">
      <Icon
        className={cn('mt-0.5 h-4 w-4 shrink-0',
          requirement.status === 'ok' ? 'text-emerald-600' : requirement.status === 'note' ? 'text-muted-foreground' : 'text-destructive')}
        aria-hidden="true"
      />
      <span className="sr-only">{requirement.status === 'ok' ? 'Met: ' : requirement.status === 'note' ? 'Note: ' : 'Not met: '}</span>
      <span className="w-14 shrink-0 font-medium">{requirement.label}</span>
      <span className={cn('min-w-0', requirement.status === 'problem' ? 'text-destructive' : 'text-muted-foreground')}>
        {requirement.detail}
      </span>
    </li>
  )
}
