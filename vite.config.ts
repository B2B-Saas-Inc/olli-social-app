import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import path from 'path'

// Source maps are uploaded to PostHog error tracking only when the build has
// both variables (set them in Vercel). Otherwise no maps are generated.
const personalApiKey = process.env.POSTHOG_PERSONAL_API_KEY
const projectId = process.env.POSTHOG_PROJECT_ID
const uploadSourceMaps = Boolean(personalApiKey && projectId)

async function sourceMapUpload() {
if (!personalApiKey || !projectId) return []
const { default: posthog } = await import('@posthog/rollup-plugin')
return [
posthog({
personalApiKey,
projectId,
host: process.env.POSTHOG_APP_HOST || 'https://us.posthog.com',
sourcemaps: { enabled: true, releaseName: 'olli-social-web', deleteAfterUpload: true },
}),
]
}

export default defineConfig(async () => ({
plugins: [react(), ...(await sourceMapUpload())],
build: {
sourcemap: uploadSourceMaps ? ('hidden' as const) : false,
},
resolve: {
alias: {
'@': path.resolve(__dirname, './src'),
},
},
// The writing check's worker loads its own chunks.
worker: { format: 'es' as const },
// Pre-bundling would separate the checker from its .wasm file.
optimizeDeps: { exclude: ['harper.js'] },
server: {
port: 3001,
proxy: {
'/v1': {
target: 'http://localhost:3000',
changeOrigin: true,
},
'/ingest': {
target: 'http://localhost:3000',
changeOrigin: true,
},
},
},
}))
