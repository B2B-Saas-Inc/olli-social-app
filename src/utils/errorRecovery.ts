// How each browser, and Vite, word a code-split file that could not be loaded:
// the connection dropped, or a deploy removed the file this tab still asks for.
const CHUNK_LOAD_MESSAGES = [
  /failed to fetch dynamically imported module/i, // Chromium
  /error loading dynamically imported module/i, // Firefox
  /importing a module script failed/i, // Safari
  /is not a valid javascript mime type/i, // Safari, when index.html answers instead
  /unable to preload css/i, // Vite
]

export function isChunkLoadError(error: unknown): boolean {
  if (!(error instanceof Error)) return false
  return CHUNK_LOAD_MESSAGES.some((pattern) => pattern.test(error.message))
}

interface BoundarySnapshot {
  hasError: boolean
  resetKey?: string
}

// An error clears when the key changes while it is already on screen. An error
// thrown by the very render that changed the key belongs to the new page and stays.
export function shouldClearError(previous: BoundarySnapshot, current: BoundarySnapshot): boolean {
  return previous.hasError && current.hasError && previous.resetKey !== current.resetKey
}
