import { useCallback, useEffect, useMemo, useRef, useState } from 'react'
import { Link, useNavigate, useParams } from 'react-router-dom'
import toast from 'react-hot-toast'
import { AlertTriangle, ArrowLeft, Loader2, Palette as PaletteIcon, RotateCcw } from 'lucide-react'
import { useWorkspace } from '@/hooks/useWorkspace'
import { useRole } from '@/hooks/useRole'
import { useAuthStore } from '@/stores/authStore'
import {
  useLibraryAsset, useRetryStudioTemplate, useSaveStudioRender, useStudioBrandKit, useStudioImages, useStudioRenders,
  useStudioSource, useStudioTemplate, useSuggestStudioCopy, useUpdateStudioTemplate,
} from '@/hooks/useStudio'
import { LoadingSpinner } from '@/components/shared/LoadingSpinner'
import { StudioCanvas } from '@/components/studio/StudioCanvas'
import { FillPanel } from '@/components/studio/FillPanel'
import type { ExportAction } from '@/components/studio/FillPanel'
import { DesignPanel } from '@/components/studio/DesignPanel'
import { BrandKitDialog } from '@/components/studio/BrandKitDialog'
import { LibraryImagePicker } from '@/components/studio/LibraryImagePicker'
import { FeedFillSection } from '@/components/studio/FeedFillSection'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Switch } from '@/components/ui/switch'
import { Tabs, TabsList, TabsTrigger } from '@/components/ui/tabs'
import { apiErrorMessage } from '@/utils/apiError'
import { renderJpeg, renderPng, downloadBlob, pngName } from '@/lib/studio/canvas'
import type { DrawReport } from '@/lib/studio/draw'
import { moveLayer, updateLayer } from '@/lib/studio/edit'
import { captionFor, imagesNeeded, initialValues, normalizeValues } from '@/lib/studio/fill'
import { feedValues, hasTokens } from '@/lib/studio/feed'
import type { FeedFill } from '@/lib/studio/feed'
import { ensureFonts } from '@/lib/studio/fonts'
import { mainKey, resetSize, sizesOf, viewOf, withAllSizes, withEveryLayer, writeView } from '@/lib/studio/sizes'
import type { SizeView } from '@/lib/studio/sizes'
import { fontsUsed, themeFor } from '@/lib/studio/style'
import type {
  FillValue, FillValues, ImageLayer, StudioDefinition, StudioFeedItem, StudioField, StudioTemplate,
} from '@/lib/studio/types'

type PickTarget = { kind: 'field'; field: StudioField } | { kind: 'layer'; layer: ImageLayer }

export default function StudioTemplatePage() {
  const { templateId = '' } = useParams()
  const { workspaceId } = useWorkspace()
  const query = useStudioTemplate(workspaceId, templateId)
  const template = query.data

  if (query.isLoading) return <LoadingSpinner />
  if (query.isError || !template) {
    return (
      <div className="mx-auto max-w-md py-16 text-center">
        <p className="font-medium">This template could not be opened.</p>
        <p className="mt-1 text-sm text-muted-foreground">{apiErrorMessage(query.error, 'It may have been deleted.')}</p>
        <Button asChild variant="outline" className="mt-4"><Link to="/studio">Back to Studio</Link></Button>
      </div>
    )
  }
  if (template.status !== 'ready' || !template.definition) return <NotReady template={template} />
  // Keyed so a different template starts with fresh state.
  return <TemplateEditor key={template.id} template={template as StudioTemplate & { definition: StudioDefinition }} />
}

function NotReady({ template }: { template: StudioTemplate }) {
  const { workspaceId } = useWorkspace()
  const retry = useRetryStudioTemplate(workspaceId)
  const failed = template.status === 'failed'

  return (
    <div className="mx-auto flex max-w-lg flex-col items-center gap-4 py-10 text-center">
      {template.source_image_url && (
        <img src={template.source_image_url} alt="" className="max-h-80 rounded-md border object-contain opacity-80" />
      )}
      {failed ? (
        <>
          <AlertTriangle className="h-6 w-6 text-amber-600" />
          <p className="font-medium">{template.failure_reason || 'Olli could not read this post.'}</p>
          <Button
            onClick={() => retry.mutate(template.id, {
              onError: (error) => toast.error(apiErrorMessage(error, 'The screenshot could not be read again.')),
            })}
            disabled={retry.isPending}
          >
            <RotateCcw className="mr-2 h-4 w-4" /> Try again (one AI request)
          </Button>
        </>
      ) : (
        <>
          <Loader2 className="h-6 w-6 animate-spin text-primary" />
          <p className="font-medium">Reading the post…</p>
          <p className="text-sm text-muted-foreground">Olli is turning the layout, words and colours into a template.</p>
        </>
      )}
      <Button asChild variant="link"><Link to="/studio">Back to Studio</Link></Button>
    </div>
  )
}

function sameCut(a: DrawReport['truncated'], b: DrawReport['truncated']) {
  return a.length === b.length && a.every((id, i) => id === b[i])
}

function TemplateEditor({ template }: { template: StudioTemplate & { definition: StudioDefinition } }) {
  const navigate = useNavigate()
  const { workspaceId } = useWorkspace()
  const { isAdmin } = useRole()
  const userId = useAuthStore((s) => s.user?.id)
  const canEdit = isAdmin || (!!userId && template.created_by_id === userId)

  const kitQuery = useStudioBrandKit(workspaceId)
  const update = useUpdateStudioTemplate(workspaceId, template.id)
  const suggest = useSuggestStudioCopy(workspaceId, template.id)
  const saveRender = useSaveStudioRender(workspaceId, template.id)
  const renders = useStudioRenders(workspaceId, template.id, true)

  const [mode, setMode] = useState<'fill' | 'design'>('fill')
  const [draft, setDraft] = useState<StudioDefinition | null>(null)
  const definition = draft ?? template.definition
  const [values, setValues] = useState<FillValues>(() => initialValues(withEveryLayer(template.definition)))
  // Which size is shown and edited. Fill-in values are shared by every size.
  const [sizeKey, setSizeKey] = useState(() => mainKey(template.definition))
  const [selectedLayerId, setSelectedLayerId] = useState<string | null>(null)
  const [sourceOpacity, setSourceOpacity] = useState(0)
  const [fontsVersion, setFontsVersion] = useState(0)
  const [cut, setCut] = useState<DrawReport['truncated']>([])
  const [exporting, setExporting] = useState<ExportAction | null>(null)
  const [pickTarget, setPickTarget] = useState<PickTarget | null>(null)
  const [kitOpen, setKitOpen] = useState(false)
  const [name, setName] = useState(template.name)
  const [filledFrom, setFilledFrom] = useState<{ item: StudioFeedItem; missing: FeedFill['missing'] } | null>(null)

  const sizes = useMemo(() => sizesOf(definition), [definition])
  const active = sizes.find((size) => size.key === sizeKey) ?? sizes[0]!
  const view = active.definition
  // Every size's layers, for finding fields, fonts and pictures.
  const everyLayer = useMemo(() => withEveryLayer(definition), [definition])

  const theme = useMemo(
    () => themeFor(definition, kitQuery.data, template.use_brand_kit),
    [definition, kitQuery.data, template.use_brand_kit],
  )
  const imageIds = useMemo(() => imagesNeeded(everyLayer, values, theme), [everyLayer, values, theme])
  const { images, loading: imagesLoading, failed: imagesFailed } = useStudioImages(workspaceId, imageIds)
  const sourceQuery = useStudioSource(workspaceId, mode === 'design' ? template : undefined)
  const source = useMemo(
    () => (sourceQuery.data ? { image: sourceQuery.data, box: template.source_box, opacity: sourceOpacity } : undefined),
    [sourceQuery.data, template.source_box, sourceOpacity],
  )
  const families = useMemo(() => fontsUsed(everyLayer, theme.fonts), [everyLayer, theme.fonts])
  const samples = useMemo(() => initialValues(everyLayer), [everyLayer])
  const hasFeedLayers = everyLayer.layers.some((l) => l.type !== 'shape' && hasTokens(l.bind))
  const logo = useLibraryAsset(workspaceId, kitQuery.data?.logo_asset_id)

  // Text drawn before its font arrives uses a fallback face; draw again once it is here.
  useEffect(() => {
    let current = true
    ensureFonts(families, [400, 500, 600, 700, 800, 900]).then(() => current && setFontsVersion((v) => v + 1))
    return () => { current = false }
  }, [families])

  const onDrawn = useCallback((report: DrawReport) => {
    setCut((previous) => (sameCut(previous, report.truncated) ? previous : report.truncated))
  }, [])

  const cutList = cut.map((id) => {
    const layer = view.layers.find((l) => l.id === id)
    const key = layer && layer.type !== 'shape' ? layer.field ?? null : null
    const field = definition.fields.find((f) => f.key === key)
    return { key, label: field?.label ?? layer?.name ?? 'Text' }
  })
  const dirty = draft !== null

  // A template's first thumbnail is its own design, made once its fonts and images are in.
  const thumbnailMade = useRef(!!template.thumbnail_url)
  useEffect(() => {
    if (thumbnailMade.current || !canEdit || imagesLoading || fontsVersion === 0 || dirty) return
    thumbnailMade.current = true
    renderPng({ definition, values: initialValues(definition), theme, images }, 480)
      .then(({ blob }) => update.mutate({ thumbnail: blob }))
      .catch(() => { /* the screenshot stays as the thumbnail */ })
  }, [canEdit, imagesLoading, fontsVersion, dirty, definition, theme, images, update])

  function fillFromFeed(item: StudioFeedItem) {
    const fill = feedValues(everyLayer, item, values)
    setValues(fill.values)
    setFilledFrom({ item, missing: fill.missing })
    toast.success(fill.filled.length ? 'Filled in from the feed. Change anything you like.' : 'This item had nothing for the feed layers.')
  }

  function changeValue(key: string, value: FillValue | undefined) {
    setValues((current) => {
      const next = { ...current }
      if (value === undefined) delete next[key]
      else next[key] = value
      return next
    })
  }

  // Draws one size at full resolution: a PNG to download, or a JPEG for the
  // Library, which every network takes and which fits their size limits.
  async function drawSize(size: SizeView, format: 'png' | 'jpeg') {
    const render = format === 'png' ? renderPng : renderJpeg
    const { blob } = await render({ definition: size.definition, values, theme, images })
    return blob
  }

  async function exportImage(action: ExportAction) {
    setExporting(action)
    try {
      await ensureFonts(families, [400, 500, 600, 700, 800, 900])
      if (action === 'download') {
        downloadBlob(await drawSize(active, 'png'), pngName(sizes.length > 1 ? `${template.name} ${active.key}` : template.name))
        return
      }
      // Every size, the template's own first: saved as one Library stack.
      const files: Blob[] = []
      for (const size of sizes) files.push(await drawSize(size, 'jpeg'))
      const caption = captionFor(definition, values)
      const { draftId } = await saveRender.mutateAsync({
        files, values: normalizeValues(definition, values), caption, compose: action === 'compose',
        feedItemId: filledFrom?.item.id,
      })
      if (action === 'compose' && draftId) {
        navigate(`/compose?draft=${draftId}`)
      } else {
        toast.success(`Saved ${files.length} sizes to the Library as one stack`)
      }
    } catch (error) {
      toast.error(apiErrorMessage(error, 'The image could not be made.'))
    } finally {
      setExporting(null)
    }
  }

  // An edit to the size on show: its own canvas and layers, the shared rest.
  function editView(change: (view: StudioDefinition) => StudioDefinition) {
    setDraft((d) => {
      const current = d ?? template.definition
      return writeView(current, active.key, change(viewOf(current, active.key)))
    })
  }

  function saveDesign() {
    if (!draft) return
    // Saving stores every size, so each changes only when it is edited from now on.
    const toSave = withAllSizes(draft)
    renderPng({ definition: toSave, values: initialValues(withEveryLayer(toSave)), theme, images }, 480)
      .catch(() => null)
      .then((thumbnail) => update.mutateAsync({ definition: toSave, thumbnail: thumbnail?.blob }))
      .then((saved) => {
        setDraft(null)
        if (saved.definition) {
          const every = withEveryLayer(saved.definition)
          setValues((current) => ({ ...initialValues(every), ...normalizeValues(every, current) }))
        }
        toast.success('Design saved')
      })
      .catch((error) => toast.error(apiErrorMessage(error, 'The design could not be saved.')))
  }

  function renameTo(next: string) {
    const trimmed = next.trim()
    if (!trimmed || trimmed === template.name) {
      setName(template.name)
      return
    }
    update.mutate({ name: trimmed }, { onError: (error) => toast.error(apiErrorMessage(error, 'The name could not be saved.')) })
  }

  return (
    <div className="flex h-full flex-col">
      <header className="mb-4 flex flex-wrap items-center gap-3">
        <Button asChild variant="ghost" size="icon" aria-label="Back to Studio">
          <Link to="/studio"><ArrowLeft className="h-5 w-5" /></Link>
        </Button>
        {canEdit ? (
          <Input
            value={name}
            onChange={(e) => setName(e.target.value)}
            onBlur={(e) => renameTo(e.target.value)}
            onKeyDown={(e) => e.key === 'Enter' && e.currentTarget.blur()}
            maxLength={120}
            aria-label="Template name"
            className="h-9 max-w-xs border-transparent bg-transparent text-lg font-semibold shadow-none hover:border-border focus:border-border"
          />
        ) : (
          <h1 className="text-lg font-semibold">{template.name}</h1>
        )}
        <div className="ml-auto flex flex-wrap items-center gap-3">
          <label className="flex items-center gap-2 text-sm" title={kitQuery.data?.configured ? undefined : 'An admin sets up the brand kit first'}>
            <Switch
              aria-label="Use my brand"
              checked={template.use_brand_kit}
              disabled={!canEdit || update.isPending}
              onCheckedChange={(on) => update.mutate({ use_brand_kit: on })}
            />
            Use my brand
          </label>
          <Button variant="outline" size="sm" onClick={() => setKitOpen(true)}>
            <PaletteIcon className="mr-2 h-4 w-4" /> Brand kit
          </Button>
          {canEdit && (
            <Tabs value={mode} onValueChange={(v) => setMode(v as 'fill' | 'design')}>
              <TabsList>
                <TabsTrigger value="fill">Fill in</TabsTrigger>
                <TabsTrigger value="design">Edit design{dirty ? ' •' : ''}</TabsTrigger>
              </TabsList>
            </Tabs>
          )}
        </div>
      </header>

      {template.use_brand_kit && kitQuery.data && !kitQuery.data.configured && (
        <p className="mb-3 rounded-md bg-amber-50 px-3 py-2 text-sm text-amber-800">
          "Use my brand" is on, but no brand kit is set up yet, so the template's own colours are shown.
          {isAdmin ? ' Open Brand kit to set it up.' : ' Ask a workspace admin to set it up.'}
        </p>
      )}

      <div className="grid flex-1 gap-6 lg:grid-cols-[minmax(0,1fr)_380px]">
        <div className="flex min-h-[320px] flex-col items-center justify-start gap-2">
          <SizePicker
            sizes={sizes}
            active={active.key}
            onPick={setSizeKey}
            design={mode === 'design'}
            onReset={() => setDraft((d) => resetSize(d ?? template.definition, active.key))}
          />
          <div className="flex max-h-[calc(100vh-14rem)] w-full items-start justify-center">
            <StudioCanvas
              definition={view}
              values={values}
              theme={theme}
              images={images}
              fontsVersion={fontsVersion}
              source={mode === 'design' && active.main ? source : undefined}
              selectedLayerId={mode === 'design' ? selectedLayerId : null}
              onSelectLayer={mode === 'design' ? setSelectedLayerId : undefined}
              onMoveLayer={mode === 'design' ? (id, dx, dy) => editView((v) => moveLayer(v, id, dx, dy)) : undefined}
              onDrawn={onDrawn}
              guides={mode === 'design'}
              className="max-h-[calc(100vh-14rem)]"
            />
          </div>
          <p className="text-xs text-muted-foreground">
            {view.canvas.width} × {view.canvas.height}
            {imagesLoading && ' · loading images…'}
            {imagesFailed > 0 && ` · ${imagesFailed} image${imagesFailed === 1 ? '' : 's'} could not be loaded`}
          </p>
        </div>

        <aside className="min-w-0 lg:max-h-[calc(100vh-9rem)] lg:overflow-y-auto lg:pr-1">
          {mode === 'design' && canEdit ? (
            <DesignPanel
              definition={view}
              onChange={(next) => editView(() => next)}
              shownPalette={theme.palette}
              usingBrandKit={template.use_brand_kit && !!kitQuery.data?.configured}
              selectedLayerId={selectedLayerId}
              onSelectLayer={setSelectedLayerId}
              sourceOpacity={sourceOpacity}
              onSourceOpacity={setSourceOpacity}
              hasSource={!!template.source_image_url}
              onPickLayerImage={(layer) => setPickTarget({ kind: 'layer', layer })}
              dirty={dirty}
              saving={update.isPending}
              onSave={saveDesign}
              onDiscard={() => {
                setDraft(null)
                setSelectedLayerId(null)
              }}
            />
          ) : (
            <>
              {dirty && (
                <p className="mb-4 rounded-md bg-amber-50 px-3 py-2 text-xs text-amber-800">
                  The design has changes that are not saved. Save or discard them under Edit design before making images.
                </p>
              )}
              <FillPanel
                fields={definition.fields}
                values={values}
                samples={samples}
                onChange={changeValue}
                images={images}
                feedSection={hasFeedLayers ? (
                  <FeedFillSection
                    workspaceId={workspaceId}
                    onFill={fillFromFeed}
                    filledFrom={filledFrom}
                    onClear={() => setFilledFrom(null)}
                  />
                ) : undefined}
                onPickImage={(field) => setPickTarget({ kind: 'field', field })}
                onSuggest={(topic) => suggest.mutate(topic, {
                  onSuccess: (suggested) => {
                    setValues((current) => ({ ...current, ...suggested }))
                    toast.success('New words are in. Change anything you like.')
                  },
                  onError: (error) => toast.error(apiErrorMessage(error, 'Olli could not write copy just now.')),
                })}
                suggesting={suggest.isPending}
                onExport={exportImage}
                exporting={exporting}
                exportDisabled={dirty || imagesLoading}
                cut={cutList}
                sizeCount={sizes.length}
                shownSize={active.key === 'main' ? 'original' : active.key}
              />
              <RecentRenders
                renders={renders.data ?? []}
                onUse={(renderValues) => {
                  setValues({ ...initialValues(everyLayer), ...normalizeValues(definition, renderValues) })
                  setFilledFrom(null)
                  toast.success('Filled in from an earlier image')
                }}
              />
            </>
          )}
        </aside>
      </div>

      <LibraryImagePicker
        open={!!pickTarget}
        onOpenChange={(open) => !open && setPickTarget(null)}
        title={pickTarget?.kind === 'field' ? `Choose ${pickTarget.field.label.toLowerCase()}` : 'Choose the starting image'}
        onPick={(asset) => {
          if (pickTarget?.kind === 'field') changeValue(pickTarget.field.key, { asset_id: asset.id })
          if (pickTarget?.kind === 'layer') {
            const id = pickTarget.layer.id
            editView((v) => updateLayer(v, id, (l) => ({ ...l, asset_id: asset.id }) as ImageLayer))
          }
        }}
      />

      <BrandKitDialog
        open={kitOpen}
        onOpenChange={setKitOpen}
        kit={kitQuery.data}
        logoThumbnail={logo.data ? logo.data.thumbnail_url || logo.data.file_url || logo.data.url : null}
        canEdit={isAdmin}
      />
    </div>
  )
}

/** The sizes a template comes in; the one picked is shown and edited. */
function SizePicker({ sizes, active, onPick, design, onReset }: {
  sizes: SizeView[]; active: string; onPick: (key: string) => void; design: boolean; onReset: () => void
}) {
  const current = sizes.find((size) => size.key === active)
  return (
    <div className="flex w-full flex-col items-center gap-1">
      <div role="radiogroup" aria-label="Size" className="flex flex-wrap justify-center gap-1.5">
        {sizes.map((size) => {
          const { width, height } = size.definition.canvas
          const scale = 18 / Math.max(width, height)
          return (
            <button
              key={size.key}
              type="button"
              role="radio"
              aria-checked={size.key === active}
              onClick={() => onPick(size.key)}
              className={`flex items-center gap-2 rounded-md border px-2.5 py-1.5 text-xs transition-colors ${size.key === active ? 'border-primary bg-primary/5 font-medium text-primary' : 'hover:bg-muted'}`}
            >
              <span aria-hidden className="flex h-[18px] w-[18px] items-center justify-center">
                <span className="rounded-[2px] border border-current" style={{ width: width * scale, height: height * scale }} />
              </span>
              {size.label}
            </button>
          )
        })}
      </div>
      <p className="text-center text-xs text-muted-foreground">
        {design && current && !current.main ? (
          current.stored ? (
            <>
              This size has its own layout; changes here apply to it alone.{' '}
              <button type="button" className="underline" onClick={onReset}>Lay it out again from the main design</button>
            </>
          ) : 'Laid out from the main design until you change it or save. Changes here apply to this size alone.'
        ) : design ? 'The main design. Changes here apply to this size alone.'
          : `Saving makes all ${sizes.length} sizes as one stack in the Library. The words and pictures are the same in each.`}
      </p>
    </div>
  )
}

function RecentRenders({ renders, onUse }: { renders: { id: string; image_url: string | null; values: FillValues }[]; onUse: (values: FillValues) => void }) {
  if (renders.length === 0) return null
  return (
    <section className="mt-6 border-t pt-4">
      <h3 className="text-sm font-semibold">Made with this template</h3>
      <p className="mb-2 text-xs text-muted-foreground">Click one to fill in the same words again.</p>
      <ul className="grid grid-cols-4 gap-2">
        {renders.slice(0, 8).map((render) => (
          <li key={render.id}>
            <button
              type="button"
              onClick={() => onUse(render.values)}
              className="block w-full overflow-hidden rounded-md border focus:outline-none focus-visible:ring-2 focus-visible:ring-ring"
            >
              {render.image_url ? (
                <img src={render.image_url} alt="" loading="lazy" className="aspect-square w-full bg-muted object-cover" />
              ) : (
                <span className="block aspect-square w-full bg-muted" />
              )}
            </button>
          </li>
        ))}
      </ul>
    </section>
  )
}
