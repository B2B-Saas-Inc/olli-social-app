import {
  BIO_NETWORKS, buttonLook, fontStack, highlightLook, paletteFor, radiusFor, scheduleState, type BioFormText, type BioPage, type BioTheme,
} from '@/lib/bioPages'
import { BioIcon, brandColor, glyphOnBrand, iconLabel } from './BioIcon'

/** What a click on the preview asks the editor to open. */
export type BioPreviewTarget = { type: 'item'; id: string } | { type: 'profile' } | { type: 'form' }

interface BioPreviewProps {
  page: Pick<BioPage, 'display_name' | 'bio' | 'avatar_url' | 'items' | 'footer' | 'handle' | 'brand'> & { theme: BioTheme; form?: BioFormText }
  /** When given, every part of the preview is a button that opens its editor. */
  onSelect?: (target: BioPreviewTarget) => void
}

interface PartProps {
  label: string
  target: BioPreviewTarget
  onSelect?: (target: BioPreviewTarget) => void
  className?: string
  style?: React.CSSProperties
  children: React.ReactNode
}

/** A button when the preview is clickable, else plain markup. */
function Part({ label, target, onSelect, className, style, children }: PartProps) {
  if (!onSelect) return <div className={className} style={style}>{children}</div>
  return (
    <button type="button" aria-label={label} title={label} onClick={() => onSelect(target)} className={`${className ?? ''} ${FOCUS} cursor-pointer`} style={style}>
      {children}
    </button>
  )
}

const FOCUS = 'focus-visible:outline focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-[#4F46E5]'

/**
 * The page as a phone shows it, drawn from the same palette, icons and button
 * styles the server uses. Only what visitors see now is drawn: switched-off
 * links and ones outside their schedule are left out, as on the real page.
 * Clicking a link, icon or heading opens it in the editor; clicking the picture,
 * name or description opens the Design tab.
 */
export function BioPreview({ page, onSelect }: BioPreviewProps) {
  const { theme } = page
  const colors = paletteFor(theme.preset, page.brand)
  const radius = radiusFor(theme.shape)
  const button = buttonLook(colors, theme.button_style)
  const stand = highlightLook(colors, theme.button_style)
  const branded = theme.preset === 'brand' && page.brand.configured
  const fonts = branded ? page.brand.fonts : undefined
  const sources = branded ? page.brand.font_sources : undefined
  const heading = fontStack(fonts?.heading, sources?.heading.category)
  const body = fontStack(fonts?.body, sources?.body.category)
  const shown = page.items.filter((item) => item.enabled && scheduleState(item) === 'live')
  const socials = shown.filter((item) => item.kind === 'social')
  const rest = shown.filter((item) => item.kind !== 'social')
  const title = page.display_name || page.handle
  const logo = !page.avatar_url && theme.show_logo ? page.brand.logo_url : null
  const interactive = !!onSelect

  return (
    <div
      role="group"
      aria-label={interactive ? `Preview of the page for ${title}. Select a part to edit it.` : `Preview of the page for ${title}`}
      className="mx-auto w-[300px] rounded-[2.25rem] border-[10px] border-gray-900 bg-gray-900 shadow-lg"
    >
      <div
        className="h-[560px] overflow-y-auto rounded-[1.5rem] px-4 pb-4 pt-8"
        style={{ background: colors.bg, color: colors.text, fontFamily: body }}
      >
        <div className="flex min-h-full flex-col">
          <header className="text-center">
            <Part onSelect={onSelect} label="Edit the picture, name and description" target={{ type: 'profile' }} className="block w-full rounded-lg">
              {page.avatar_url ? (
                <img src={page.avatar_url} alt="" className="mx-auto mb-3 h-20 w-20 rounded-full object-cover" />
              ) : logo ? (
                <img src={logo} alt="" className="mx-auto mb-3 max-h-14 max-w-[70%] object-contain" />
              ) : null}
              <span className="block text-lg font-bold leading-tight" style={{ fontFamily: heading }}>{title}</span>
              {page.bio && <span className="mx-auto mt-1 block whitespace-pre-line text-xs" style={{ color: colors.muted }}>{page.bio}</span>}
            </Part>
            {socials.length > 0 && (
              <ul className="mt-3 flex flex-wrap justify-center gap-1.5">
                {socials.map((item) => {
                  const network = item.network ?? 'website'
                  const style = theme.icon_style
                  return (
                    <li key={item.id}>
                      <Part
                        onSelect={onSelect}
                        label={`Edit ${BIO_NETWORKS[network] ?? iconLabel(network)}`}
                        target={{ type: 'item', id: item.id }}
                        className="flex h-9 w-9 items-center justify-center"
                        style={{
                          borderRadius: `min(${radius}, 50%)`,
                          color: style === 'filled' ? colors.button_text : style === 'brand' ? glyphOnBrand(network) : colors.text,
                          background: style === 'filled' ? colors.button_bg : style === 'brand' ? brandColor(network) : undefined,
                          border: style === 'outline' ? `2px solid ${colors.text}` : style === 'filled' ? `1px solid ${colors.border}` : undefined,
                          boxShadow: style === 'brand' ? `0 0 0 1px ${colors.border}` : undefined,
                        }}
                      >
                        <BioIcon network={network} size={18} />
                      </Part>
                    </li>
                  )
                })}
              </ul>
            )}
          </header>
          <nav className="mt-5 flex flex-col gap-2" aria-label="Links">
            {rest.map((item) =>
              item.kind === 'header' ? (
                <Part
                        onSelect={onSelect}
                  key={item.id}
                  label={`Edit the heading ${item.title}`}
                  target={{ type: 'item', id: item.id }}
                  className="mt-2 block w-full text-center text-[10px] font-semibold uppercase tracking-wider"
                  style={{ color: colors.muted, fontFamily: heading }}
                >
                  {item.title}
                </Part>
              ) : (
                <Part
                        onSelect={onSelect}
                  key={item.id}
                  label={`Edit ${item.title}`}
                  target={{ type: 'item', id: item.id }}
                  className={`block w-full px-3 text-center text-sm ${item.highlighted ? 'py-3.5 font-bold' : 'py-3 font-semibold'}`}
                  style={{
                    borderRadius: radius,
                    borderStyle: 'solid',
                    borderWidth: button.width,
                    borderColor: item.highlighted ? stand.edge : button.edge,
                    background: item.highlighted ? stand.fill : button.fill,
                    color: item.highlighted ? stand.text : button.text,
                    boxShadow: item.highlighted ? stand.shadow : button.shadow,
                  }}
                >
                  {item.highlighted && <span aria-hidden="true">★ </span>}
                  {item.title}
                </Part>
              ),
            )}
            {rest.length === 0 && <p className="text-center text-xs" style={{ color: colors.muted }}>Links you add appear here.</p>}
          </nav>
          {page.form?.enabled && (
            <Part
              onSelect={onSelect}
              label="Edit the sign-up form"
              target={{ type: 'form' }}
              className="mt-5 block w-full p-3 text-left"
              style={{ border: `1px solid ${colors.border}`, borderRadius: radius }}
            >
              <span className="block text-sm font-bold" style={{ fontFamily: heading }}>{page.form.heading}</span>
              {page.form.message && <span className="mt-0.5 block whitespace-pre-line text-xs" style={{ color: colors.muted }}>{page.form.message}</span>}
              {['Name', 'Email'].map((field) => (
                <span key={field} className="mt-2 block rounded border bg-white px-2 py-1.5 text-xs text-gray-500" style={{ borderColor: colors.border }}>{field}</span>
              ))}
              <span
                className="mt-2 block px-3 py-2.5 text-center text-sm font-semibold"
                style={{ borderRadius: radius, borderStyle: 'solid', borderWidth: button.width, borderColor: button.edge, background: button.fill, color: button.text, boxShadow: button.shadow }}
              >
                {page.form.button}
              </span>
            </Part>
          )}
          <footer className="mt-auto pt-6 text-center text-[10px]" style={{ color: colors.muted }}>
            {page.footer && <p className="underline">Made with Olli Social</p>}
            <p>Report this page · Privacy</p>
          </footer>
        </div>
      </div>
    </div>
  )
}
