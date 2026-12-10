import type { Config } from 'tailwindcss'

// Colours come from the Olli Social design tokens (vendor/olli-social-design/tokens).
// The preset adds the semantic names (surface-canvas, text-secondary, fill-brand and so
// on). The shadcn-style names below point at the same tokens so existing components
// keep working while they move to the semantic names. Each goes through color-mix so
// opacity modifiers such as bg-primary/10 still work on a CSS variable.
const token = (name: string) =>
  `color-mix(in srgb, var(--olli-color-${name}) calc(<alpha-value> * 100%), transparent)`

const config: Config = {
  darkMode: ['class'],
  content: ['./index.html', './src/**/*.{ts,tsx}'],
  presets: [require('@olli-social/tokens/tailwind-preset')],
  theme: {
    extend: {
      colors: {
        border: token('border-subtle'),
        input: token('border-default'),
        ring: token('focus-ring'),
        background: token('surface-canvas'),
        foreground: token('text-primary'),
        primary: {
          DEFAULT: token('fill-brand'),
          foreground: token('text-on-brand'),
          hover: token('fill-brand-hover'),
        },
        secondary: {
          DEFAULT: token('surface-muted'),
          foreground: token('text-primary'),
        },
        destructive: {
          DEFAULT: token('status-negative-fill'),
          foreground: token('text-on-brand'),
        },
        muted: {
          DEFAULT: token('surface-muted'),
          foreground: token('text-secondary'),
        },
        accent: {
          DEFAULT: token('surface-muted'),
          foreground: token('text-primary'),
        },
        card: {
          DEFAULT: token('surface-raised'),
          foreground: token('text-primary'),
        },
        popover: {
          DEFAULT: token('surface-raised'),
          foreground: token('text-primary'),
        },
        // The sidebar is light: raised surface, secondary text, selected fill.
        sidebar: {
          DEFAULT: token('surface-raised'),
          foreground: token('text-secondary'),
          active: token('fill-selected'),
          muted: token('fill-ghost-neutral-hover'),
        },
      },
      fontFamily: {
        sans: ['var(--olli-font-family-ui)'],
        mono: ['var(--olli-font-family-code)'],
      },
      spacing: {
        sidebar: 'var(--olli-size-sidebar)',
        'sidebar-rail': 'var(--olli-size-sidebar-rail)',
      },
      transitionDuration: {
        disclosure: 'var(--olli-motion-disclosure-duration)',
      },
      transitionTimingFunction: {
        disclosure: 'var(--olli-motion-disclosure-easing)',
      },
      zIndex: {
        sticky: 'var(--olli-layer-sticky)',
        floating: 'var(--olli-layer-floating)',
        overlay: 'var(--olli-layer-overlay)',
      },
    },
  },
  plugins: [require('tailwindcss-animate'), require('@tailwindcss/typography')],
}

export default config
