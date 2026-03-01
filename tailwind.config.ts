import type { Config } from 'tailwindcss'

const config: Config = {
darkMode: ['class'],
content: ['./index.html', './src/**/*.{ts,tsx}'],
theme: {
extend: {
colors: {
border: '#E5E7EB',
input: '#E5E7EB',
ring: '#4F46E5',
background: '#F9FAFB',
foreground: '#111827',
primary: {
DEFAULT: '#4F46E5',
foreground: '#FFFFFF',
hover: '#4338CA',
},
secondary: {
DEFAULT: '#F3F4F6',
foreground: '#374151',
},
destructive: {
DEFAULT: '#EF4444',
foreground: '#FFFFFF',
},
muted: {
DEFAULT: '#F3F4F6',
foreground: '#6B7280',
},
accent: {
DEFAULT: '#F3F4F6',
foreground: '#374151',
},
card: {
DEFAULT: '#FFFFFF',
foreground: '#111827',
},
sidebar: {
DEFAULT: '#1E1B4B',
foreground: '#E0E7FF',
active: '#4F46E5',
muted: '#6366F1',
},
},
borderRadius: {
lg: '0.5rem',
md: 'calc(0.5rem - 2px)',
sm: 'calc(0.5rem - 4px)',
},
},
},
plugins: [require('tailwindcss-animate'), require('@tailwindcss/typography')],
}

export default config

