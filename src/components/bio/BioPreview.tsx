import { BIO_NETWORKS, buttonLook, fontStack, paletteFor, radiusFor, scheduleState, type BioPage, type BioTheme } from '@/lib/bioPages'
import { BioIcon, brandColor, glyphOnBrand, iconLabel } from './BioIcon'

interface BioPreviewProps {
  page: Pick<BioPage, 'display_name' | 'bio' | 'avatar_url' | 'items' | 'footer' | 'handle' | 'brand'> & { theme: BioTheme }
}

/**
 * The page as a phone shows it, drawn from the same palette, icons and button
 * styles the server uses. Only what visitors see now is drawn: switched-off
 * links and ones outside their schedule are left out, as on the real page.
 */
export function BioPreview({ page }: BioPreviewProps) {
  const { theme } = page
  const colors = paletteFor(theme.preset, page.brand)
  const radius = radiusFor(theme.shape)
  const button = buttonLook(colors, theme.button_style)
  const fonts = theme.preset === 'brand' && page.brand.configured ? page.brand.fonts : undefined
  const heading = fontStack(fonts?.heading)
  const body = fontStack(fonts?.body)
  const shown = page.items.filter((item) => item.enabled && scheduleState(item) === 'live')
  const socials = shown.filter((item) => item.kind === 'social')
  const rest = shown.filter((item) => item.kind !== 'social')
  const title = page.display_name || page.handle
  const logo = !page.avatar_url && theme.show_logo ? page.brand.logo_url : null

  return (
    <div
      role="img"
      aria-label={`Preview of the page for ${title}`}
      className="mx-auto w-[300px] rounded-[2.25rem] border-[10px] border-gray-900 bg-gray-900 shadow-lg"
    >
      <div
        className="h-[560px] overflow-y-auto rounded-[1.5rem] px-4 pb-4 pt-8"
        style={{ background: colors.bg, color: colors.text, fontFamily: body }}
      >
        <div className="flex min-h-full flex-col">
          <header className="text-center">
            {page.avatar_url ? (
              <img src={page.avatar_url} alt="" className="mx-auto mb-3 h-20 w-20 rounded-full object-cover" />
            ) : logo ? (
              <img src={logo} alt="" className="mx-auto mb-3 max-h-14 max-w-[70%] object-contain" />
            ) : null}
            <h2 className="text-lg font-bold leading-tight" style={{ fontFamily: heading }}>{title}</h2>
            {page.bio && <p className="mx-auto mt-1 whitespace-pre-line text-xs" style={{ color: colors.muted }}>{page.bio}</p>}
            {socials.length > 0 && (
              <ul className="mt-3 flex flex-wrap justify-center gap-1.5">
                {socials.map((item) => {
                  const network = item.network ?? 'website'
                  const style = theme.icon_style
                  return (
                    <li
                      key={item.id}
                      title={BIO_NETWORKS[network] ?? iconLabel(network)}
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
                    </li>
                  )
                })}
              </ul>
            )}
          </header>
          <nav className="mt-5 flex flex-col gap-2" aria-label="Links">
            {rest.map((item) =>
              item.kind === 'header' ? (
                <h3 key={item.id} className="mt-2 text-center text-[10px] font-semibold uppercase tracking-wider" style={{ color: colors.muted, fontFamily: heading }}>
                  {item.title}
                </h3>
              ) : (
                <div
                  key={item.id}
                  className="px-3 py-3 text-center text-sm font-semibold"
                  style={{
                    borderRadius: radius,
                    borderStyle: 'solid',
                    borderWidth: button.width,
                    borderColor: item.highlighted ? (theme.button_style === 'shadow' ? colors.text : colors.highlight_bg) : button.edge,
                    background: item.highlighted ? colors.highlight_bg : button.fill,
                    color: item.highlighted ? colors.highlight_text : button.text,
                    boxShadow: button.shadow,
                  }}
                >
                  {item.title}
                </div>
              ),
            )}
            {rest.length === 0 && <p className="text-center text-xs" style={{ color: colors.muted }}>Links you add appear here.</p>}
          </nav>
          <footer className="mt-auto pt-6 text-center text-[10px]" style={{ color: colors.muted }}>
            {page.footer && <p className="underline">Made with Olli Social</p>}
            <p>Report this page · Privacy</p>
          </footer>
        </div>
      </div>
    </div>
  )
}
