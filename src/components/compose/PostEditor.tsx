import { Link } from 'react-router-dom'
import { AlertCircle, CheckCircle2, Info, Save, Undo2 } from 'lucide-react'
import { AiScore } from '@/components/compose/AiScore'
import { ClicheToggle } from '@/components/compose/ClicheToggle'
import { MediaList } from '@/components/compose/MediaList'
import { MediaSizeChoice } from '@/components/compose/MediaSizeChoice'
import { YoutubeOptions } from './YoutubeOptions'
import { ThreadEditor } from '@/components/compose/ThreadEditor'
import { MentionTextarea } from '@/components/compose/MentionTextarea'
import { TagPreview } from '@/components/compose/TagPreview'
import { LinksRow } from '@/components/compose/LinksRow'
import { AdvancedLinks } from '@/components/compose/AdvancedLinks'
import { WritingCheckToggle } from '@/components/compose/WritingCheckToggle'
import { Button } from '@/components/ui/button'
import { Tabs, TabsContent, TabsList, TabsTrigger } from '@/components/ui/tabs'
import {
  youtubeProblems, type Version, followOriginal, OLLI_SIGNOFF, hasText, isCustomized, problemsFor, requirementsFor, resolvePost,
  sentLength, filesOf, ownFiles, setPlatformFiles, setPlatformPosts, withFiles, type ComposerState, type Requirement,
} from '@/lib/composer'
import { displayText } from '@/lib/mentions'
import { knownShortLinkSettings, type LinkChoice, type PreviewContext } from '@/lib/shortLinks'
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
  /** The networks of the accounts chosen in Publish to: each gets a tab. */
  platforms: SocialPlatform[]
  youtubeVisibilities: string[]
  tab: EditorTab
  onTabChange: (tab: EditorTab) => void
  draftStatus: DraftStatus
  onSaveDraft: () => void
  onCopy: () => void
  onClear: () => void
  /** The plan adds OLLI_SIGNOFF to every post. */
  signoff?: boolean
  /** Fills the fields in the link previews. */
  linkContext: PreviewContext
}

export function PostEditor({
  workspaceId, state, onChange, platforms, youtubeVisibilities, tab, onTabChange,
  draftStatus, onSaveDraft, onCopy, onClear, signoff = false, linkContext,
}: Props) {
  const started = hasText(state) || filesOf(state).length > 0
  const empty = !started && Object.keys(state.versions).length === 0

  const needsChanges = platforms.filter((platform) => {
    const { posts, files } = resolvePost(state, platform)
    return problemsFor(platform, posts, files, state.links, signoff).length > 0
  })

  return (
    <section aria-label="Post" className="space-y-3">
        {/* The text box first and the network tabs under it; a network gets a tab once an
            account on it is chosen in Publish to (owner feedback, 2026-12-17). */}
        <Tabs value={tab} onValueChange={(value) => onTabChange(value as EditorTab)}>
          {tab === 'original' || tab === 'advanced' ? (
            <MentionTextarea
              value={state.text}
              aria-label="Original post"
              onChange={(text) => onChange((current) => ({ ...current, text }))}
              placeholder="Write your post..."
              className="min-h-[220px]"
            />
          ) : (
            <PlatformText platform={tab} state={state} onChange={onChange} signoff={signoff} />
          )}
          <div className="mt-3 flex flex-wrap items-center justify-between gap-x-4 gap-y-2">
            {(tab === 'original' || tab === 'advanced') && (
              <p className="min-w-0 flex-1 basis-72 text-xs text-text-secondary">
                {[...displayText(state.text)].length.toLocaleString()} characters · Type @ to tag a person or company · <AiScore text={displayText(state.text)} />
              </p>
            )}
            <div className="flex flex-wrap items-center gap-x-4 gap-y-2">
              <WritingCheckToggle />
              <ClicheToggle />
            </div>
          </div>

          <TabsList className="mt-4 h-auto w-full flex-wrap justify-start gap-x-6 gap-y-1 rounded-none border-b border-border-subtle bg-transparent p-0">
            <TabsTrigger value="original" className={TAB}>Original</TabsTrigger>
            {platforms.map((platform) => {
              const { posts, files } = resolvePost(state, platform)
              const count = problemsFor(platform, posts, files, state.links, signoff).length + (platform === 'youtube' ? youtubeProblems(state.versions.youtube).length : 0)
              return (
                <TabsTrigger key={platform} value={platform} className={cn(TAB, 'gap-1.5')}>
                  {PLATFORM_NAMES[platform]}
                  {started && count > 0 && <span className="h-1.5 w-1.5 rounded-full bg-status-negative-fill" aria-hidden="true" />}
                  {started && <span className="sr-only">{count > 0 ? ', needs changes' : ', ready'}</span>}
                  {platform === 'twitter' && posts.length > 1 && <span className="text-xs text-text-secondary">({posts.length})</span>}
                  {isCustomized(state, platform) && <span className="text-xs font-normal text-text-secondary">Edited</span>}
                </TabsTrigger>
              )
            })}
            {platforms.length > 0 && (
              <TabsTrigger value="advanced" className={cn(TAB, 'gap-1.5')}>
                Advanced
                {state.links?.utm && <span className="text-xs font-normal text-text-secondary">Edited</span>}
              </TabsTrigger>
            )}
          </TabsList>

          <TabsContent value="original" className="mt-3 space-y-3">
            <p className="text-xs text-text-secondary">
              {platforms.length === 0
                ? 'What you write here goes to every network. Choose accounts in Publish to and their networks appear here as tabs.'
                : 'What you write here goes to every network. Editing a network’s tab changes only that network.'}
            </p>
            <LinksRow context={linkContext} platform={null} posts={[state.text]} settings={knownShortLinkSettings()} links={state.links} onChange={(links) => onChange(setLinks(links))} />
            {signoff && (
              <p className="text-xs text-text-secondary">
                Posts on the Free plan end with “{OLLI_SIGNOFF}”.{' '}
                <Link to={BILLING_PATH} className="text-text-link underline">Upgrade to remove it.</Link>
              </p>
            )}
            <MediaList
              workspaceId={workspaceId}
              files={filesOf(state)}
              platforms={platforms}
              onChange={(update) => onChange((current) => ({ ...withFiles(current, update(filesOf(current))), fitSizes: undefined }))}
            />
            <MediaSizeChoice state={state} onChange={onChange} />

            {needsChanges.length > 0 && started && (
              <div className="space-y-1 border-t border-border-subtle pt-3">
                <h3 className="text-sm font-medium text-text-primary">Needs changes</h3>
                <ul>
                  {needsChanges.map((platform) => (
                    <PlatformSummary key={platform} platform={platform} state={state} signoff={signoff} onOpen={() => onTabChange(platform)} />
                  ))}
                </ul>
              </div>
            )}
          </TabsContent>

          {platforms.length > 0 && (
            <TabsContent value="advanced" className="mt-3">
              <AdvancedLinks context={linkContext} settings={knownShortLinkSettings()} links={state.links} text={state.text} platform={platforms[0]!}
                onChange={(links) => onChange(setLinks(links))} />
            </TabsContent>
          )}

          {platforms.map((platform) => (
            <TabsContent key={platform} value={platform} className="mt-3 space-y-3">
              <PlatformDetails youtubeVisibilities={youtubeVisibilities} workspaceId={workspaceId} platform={platform} state={state} onChange={onChange} signoff={signoff} linkContext={linkContext} />
            </TabsContent>
          ))}
        </Tabs>

        {/* The draft's saved state is the page's sentence (ComposePage). */}
        <div className="flex flex-wrap items-center justify-end gap-2">
          {(draftStatus === 'unsaved' || draftStatus === 'failed') && (
            <Button variant="outline" size="sm" onClick={onSaveDraft} disabled={!hasText(state)}>
              <Save className="mr-1 h-3.5 w-3.5" aria-hidden /> Save draft
            </Button>
          )}
          <Button variant="ghost" size="sm" className="text-text-link" onClick={onClear} disabled={empty}>
            Clear
          </Button>
          <Button variant="ghost" size="sm" className="text-text-link" onClick={onCopy} disabled={tab === 'original' ? !state.text : !hasText(state)}>
            Copy
          </Button>
        </div>
    </section>
  )
}

const TAB = 'rounded-none border-b-2 border-transparent px-0 pb-2.5 text-text-secondary data-[state=active]:border-fill-brand data-[state=active]:bg-transparent data-[state=active]:text-text-primary data-[state=active]:shadow-none'

function PlatformSummary({ platform, state, signoff, onOpen }: { platform: SocialPlatform; state: ComposerState; signoff: boolean; onOpen: () => void }) {
  const { posts, files } = resolvePost(state, platform)
  const requirements = requirementsFor(platform, posts, files, state.links, signoff)
  const problems = requirements.filter((r) => r.status === 'problem')
  const summary = problems.length > 0
    ? problems.map((r) => r.detail).join(' ')
    : requirements.filter((r) => r.label !== 'Media').map((r) => r.detail).join(' ')

  return (
    <li>
      <button type="button" onClick={onOpen} className="flex w-full items-start gap-2 rounded-md px-2 py-1.5 text-left text-sm hover:bg-accent">
        {problems.length > 0
          ? <AlertCircle className="mt-0.5 h-4 w-4 shrink-0 text-destructive" aria-hidden="true" />
          : <CheckCircle2 className="mt-0.5 h-4 w-4 shrink-0 text-status-positive-text" aria-hidden="true" />}
        <span className="sr-only">{problems.length > 0 ? 'Needs changes: ' : 'Ready: '}</span>
        <span className="w-24 shrink-0 font-medium">{PLATFORM_NAMES[platform]}</span>
        <span className={cn('min-w-0', problems.length > 0 ? 'text-destructive' : 'text-text-secondary')}>{summary}</span>
      </button>
    </li>
  )
}

/** One network's own text, above the tabs: a thread on X, a title and description on YouTube. */
function PlatformText({ platform, state, onChange, signoff }: {
  platform: SocialPlatform
  state: ComposerState
  onChange: Props['onChange']
  signoff: boolean
}) {
  const name = PLATFORM_NAMES[platform]
  const { posts, customText, customMedia } = resolvePost(state, platform)
  const text = posts[0] ?? ''
  const limit = PLATFORM_TEXT_LIMITS[platform]
  const length = sentLength(platform, text, state.links, signoff)
  const edited = customText || customMedia
  const changeYoutube = (patch: Partial<Version>) => onChange(current => ({ ...current, versions: { ...current.versions, youtube: { ...current.versions.youtube, ...patch } } }))

  return (
    <div className="space-y-3">
      <div className="flex min-h-9 flex-wrap items-center justify-between gap-2">
        <p className="text-xs text-text-secondary">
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
          <p className={cn('text-xs tabular-nums', length > limit ? 'font-medium text-destructive' : 'text-text-secondary')}>
            {length.toLocaleString()} / {limit.toLocaleString()} {platform === 'youtube' ? 'bytes' : 'characters'}
          </p>
          <TagPreview platform={platform} text={text} />
        </>
      )}
    </div>
  )
}

/** One network's links, media, options and requirements, below the tabs. */
function PlatformDetails({ workspaceId, platform, state, onChange, youtubeVisibilities, signoff, linkContext }: {
  linkContext: PreviewContext
  youtubeVisibilities: string[]
  signoff: boolean
  workspaceId: string
  platform: SocialPlatform
  state: ComposerState
  onChange: Props['onChange']
}) {
  const name = PLATFORM_NAMES[platform]
  const { posts, files } = resolvePost(state, platform)
  const changeYoutube = (patch: Partial<Version>) => onChange(current => ({ ...current, versions: { ...current.versions, youtube: { ...current.versions.youtube, ...patch } } }))

  return (
    <>
      <LinksRow context={linkContext} platform={platform} posts={posts} settings={knownShortLinkSettings()} links={state.links} onChange={(links) => onChange(setLinks(links))} />

      <MediaList
        workspaceId={workspaceId}
        files={ownFiles(state.versions[platform]) ?? filesOf(state)}
        platforms={[platform]}
        onChange={(update) => onChange((current) => setPlatformFiles(current, platform, update(ownFiles(current.versions[platform]) ?? filesOf(current))))}
      />
      <MediaSizeChoice state={state} platform={platform} onChange={onChange} />

      {platform === 'youtube' && <YoutubeOptions workspaceId={workspaceId} value={state.versions.youtube ?? {}} change={changeYoutube} visibilities={youtubeVisibilities} />}
      <div className="space-y-1 border-t pt-3">
        <h3 className="text-sm font-medium">{name} requirements</h3>
        <ul className="space-y-1" aria-live="polite">
          {requirementsFor(platform, posts, files, state.links, signoff).map((requirement) => (
            <RequirementRow key={requirement.label + requirement.detail} requirement={requirement} />
          ))}
        </ul>
        {platform === 'twitter' && posts.length > 1 && (
          <p className="text-xs text-text-secondary">
            {files.length > 1 ? 'The images go' : 'The attachment goes'} on the first post. X charges per post, so each reply counts.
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
          requirement.status === 'ok' ? 'text-status-positive-text' : requirement.status === 'note' ? 'text-text-secondary' : 'text-destructive')}
        aria-hidden="true"
      />
      <span className="sr-only">{requirement.status === 'ok' ? 'Met: ' : requirement.status === 'note' ? 'Note: ' : 'Not met: '}</span>
      <span className="w-14 shrink-0 font-medium">{requirement.label}</span>
      <span className={cn('min-w-0', requirement.status === 'problem' ? 'text-destructive' : 'text-text-secondary')}>
        {requirement.detail}
      </span>
    </li>
  )
}
