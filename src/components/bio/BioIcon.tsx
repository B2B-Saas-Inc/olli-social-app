import icons from '../../../config/bio/icons.json'
import { contrast } from '@/lib/bioPages'

// The shapes come from the same file the server draws the page's icons from.
type Shape = { path?: string; circle?: [number, number, number]; rect?: [number, number, number, number, number] }
interface IconDef { label: string; brand: string; shapes: Shape[] }
const ICONS = icons as Record<string, IconDef>

export function iconLabel(network: string): string {
  return ICONS[network]?.label ?? network
}

export function brandColor(network: string): string {
  return ICONS[network]?.brand ?? '#374151'
}

/** White on a network's colour, unless the colour is too light for it to be seen. */
export function glyphOnBrand(network: string): string {
  return contrast(brandColor(network), '#FFFFFF') >= 3 ? '#FFFFFF' : '#000000'
}

export function BioIcon({ network, size = 22 }: { network: string; size?: number }) {
  const shapes = (ICONS[network] ?? ICONS.website)!.shapes
  return (
    <svg
      viewBox="0 0 24 24" width={size} height={size} fill="none" stroke="currentColor" strokeWidth={2}
      strokeLinecap="round" strokeLinejoin="round" aria-hidden focusable="false"
    >
      {shapes.map((shape, i) => {
        if (shape.path) return <path key={i} d={shape.path} />
        if (shape.circle) return <circle key={i} cx={shape.circle[0]} cy={shape.circle[1]} r={shape.circle[2]} />
        if (shape.rect) return <rect key={i} x={shape.rect[0]} y={shape.rect[1]} width={shape.rect[2]} height={shape.rect[3]} rx={shape.rect[4]} />
        return null
      })}
    </svg>
  )
}
