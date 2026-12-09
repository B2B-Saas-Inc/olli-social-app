import { useState } from 'react'
import { closestCenter, DndContext, KeyboardSensor, PointerSensor, useSensor, useSensors, type DragEndEvent } from '@dnd-kit/core'
import { SortableContext, sortableKeyboardCoordinates, verticalListSortingStrategy } from '@dnd-kit/sortable'
import { Heading, Link2, Loader2, Plus, UserRound } from 'lucide-react'
import { Button } from '@/components/ui/button'
import { Card, CardContent } from '@/components/ui/card'
import { Input } from '@/components/ui/input'
import { Label } from '@/components/ui/label'
import { Select, SelectContent, SelectItem, SelectTrigger, SelectValue } from '@/components/ui/select'
import { ConfirmDialog } from '@/components/shared/ConfirmDialog'
import { useAddBioItem, useRemoveBioItem, useReorderBioItems, useUpdateBioItem } from '@/hooks/useBioPage'
import { BIO_NETWORKS, moveId, type BioItem, type BioKind, type BioPage } from '@/lib/bioPages'
import { BioItemRow } from './BioItemRow'
import { BioProfilesCard } from './BioProfilesCard'

interface BioLinksTabProps {
  workspaceId: string
  page: BioPage
  canEdit: boolean
  /** A request to open one item, from a click on it in the preview. */
  reveal?: { id: string; n: number } | null
}

const ADD: { kind: BioKind; label: string; icon: typeof Link2 }[] = [
  { kind: 'link', label: 'Link', icon: Link2 },
  { kind: 'header', label: 'Heading', icon: Heading },
  { kind: 'social', label: 'Profile icon', icon: UserRound },
]

export function BioLinksTab({ workspaceId, page, canEdit, reveal }: BioLinksTabProps) {
  const add = useAddBioItem(workspaceId)
  const update = useUpdateBioItem(workspaceId)
  const remove = useRemoveBioItem(workspaceId)
  const reorder = useReorderBioItems(workspaceId)
  const [adding, setAdding] = useState<BioKind | null>(null)
  const [removing, setRemoving] = useState<BioItem | null>(null)
  const [title, setTitle] = useState('')
  const [url, setUrl] = useState('')
  const [network, setNetwork] = useState('instagram')

  const sensors = useSensors(
    useSensor(PointerSensor, { activationConstraint: { distance: 6 } }),
    useSensor(KeyboardSensor, { coordinateGetter: sortableKeyboardCoordinates }),
  )
  const ids = page.items.map((item) => item.id)
  const linkCount = page.items.filter((item) => item.kind !== 'header').length
  const atLimit = page.limits.max_links !== null && linkCount >= page.limits.max_links

  const onDragEnd = ({ active, over }: DragEndEvent) => {
    if (!over || active.id === over.id) return
    reorder.mutate(moveId(ids, ids.indexOf(String(active.id)), ids.indexOf(String(over.id))))
  }

  const reset = () => {
    setAdding(null)
    setTitle('')
    setUrl('')
    setNetwork('instagram')
  }

  const submit = (event: React.FormEvent) => {
    event.preventDefault()
    if (!adding) return
    const input =
      adding === 'header' ? { kind: adding, title } : adding === 'social' ? { kind: adding, network, url } : { kind: adding, title, url }
    add.mutate(input, { onSuccess: reset })
  }

  if (!canEdit && page.items.length === 0) {
    return <p className="py-8 text-center text-sm text-muted-foreground">No links on this page yet. An admin can add them.</p>
  }

  return (
    <div className="space-y-4">
      <BioProfilesCard workspaceId={workspaceId} page={page} canEdit={canEdit} />
      {canEdit && (
        <div className="space-y-3">
          <div className="flex flex-wrap items-center gap-2">
            {ADD.map(({ kind, label, icon: Icon }) => (
              <Button
                key={kind}
                type="button"
                size="sm"
                variant={adding === kind ? 'default' : 'outline'}
                disabled={kind !== 'header' && atLimit}
                aria-pressed={adding === kind}
                onClick={() => (adding === kind ? reset() : setAdding(kind))}
              >
                <Icon className="mr-1.5 h-4 w-4" />{label}
              </Button>
            ))}
            {page.limits.max_links !== null && (
              <span className="ml-auto text-xs text-muted-foreground" aria-live="polite">
                {linkCount} of {page.limits.max_links} links{atLimit ? '. Team allows up to 100.' : ''}
              </span>
            )}
          </div>
          {adding && (
            <Card>
              <CardContent className="p-4">
                <form onSubmit={submit} className="grid gap-3 sm:grid-cols-[1fr_1fr_auto] sm:items-end">
                  {adding === 'social' ? (
                    <div className="space-y-1.5">
                      <Label htmlFor="bio-new-network">Network</Label>
                      <Select value={network} onValueChange={setNetwork}>
                        <SelectTrigger id="bio-new-network"><SelectValue /></SelectTrigger>
                        <SelectContent>
                          {Object.entries(BIO_NETWORKS).map(([value, label]) => <SelectItem key={value} value={value}>{label}</SelectItem>)}
                        </SelectContent>
                      </Select>
                    </div>
                  ) : (
                    <div className={adding === 'header' ? 'space-y-1.5 sm:col-span-2' : 'space-y-1.5'}>
                      <Label htmlFor="bio-new-title">{adding === 'header' ? 'Heading' : 'Title'}</Label>
                      <Input id="bio-new-title" value={title} maxLength={100} required autoFocus onChange={(e) => setTitle(e.target.value)} />
                    </div>
                  )}
                  {adding !== 'header' && (
                    <div className="space-y-1.5">
                      <Label htmlFor="bio-new-url">{adding === 'social' && network === 'email' ? 'Email link (mailto:…)' : 'Address'}</Label>
                      <Input
                        id="bio-new-url"
                        value={url}
                        required
                        inputMode="url"
                        placeholder={network === 'email' && adding === 'social' ? 'mailto:hello@example.com' : 'https://'}
                        onChange={(e) => setUrl(e.target.value)}
                      />
                    </div>
                  )}
                  <Button type="submit" disabled={add.isPending}>
                    {add.isPending ? <Loader2 className="mr-1.5 h-4 w-4 animate-spin" /> : <Plus className="mr-1.5 h-4 w-4" />}Add
                  </Button>
                </form>
              </CardContent>
            </Card>
          )}
        </div>
      )}

      {page.items.length === 0 ? (
        <p className="rounded-lg border border-dashed border-border py-10 text-center text-sm text-muted-foreground">
          Add your first link. Every link is counted for you automatically.
        </p>
      ) : (
        <DndContext sensors={sensors} collisionDetection={closestCenter} onDragEnd={onDragEnd}>
          <SortableContext items={ids} strategy={verticalListSortingStrategy}>
            <ul className="space-y-2">
              {page.items.map((item) => (
                <BioItemRow
                  key={item.id}
                  item={item}
                  limits={page.limits}
                  readOnly={!canEdit}
                  saving={update.isPending && update.variables?.id === item.id}
                  onSave={(input) => canEdit && update.mutate({ id: item.id, input })}
                  onRemove={() => setRemoving(item)}
                  reveal={reveal}
                />
              ))}
            </ul>
          </SortableContext>
        </DndContext>
      )}

      <ConfirmDialog
        open={!!removing}
        onOpenChange={(open) => !open && setRemoving(null)}
        title="Remove this from your page?"
        description={removing ? `“${removing.title || BIO_NETWORKS[removing.network ?? ''] || 'This item'}” will stop appearing. Its past clicks stay in your numbers.` : ''}
        confirmLabel="Remove"
        loading={remove.isPending}
        onConfirm={() => removing && remove.mutate(removing.id, { onSuccess: () => setRemoving(null) })}
      />
    </div>
  )
}
