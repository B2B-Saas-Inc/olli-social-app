/**
 * Extracts a user-facing error message from an Axios error or generic Error.
 *
 * The Olli API returns errors as { error: string, message: string, debug?: {...} }
 * for AI controller failures, and Axios buries this under error.response.data.
 * Reading error.message directly produces useless strings like
 * "Request failed with status code 503", so we prefer the server-provided
 * message whenever it exists.
 *
 * Order of preference:
 *   1. response.data.message       (Olli API JSON shape)
 *   2. response.data.error         (alternative Olli API shape)
 *   3. response.data.error.message (legacy nested shape)
 *   4. error.message               (axios fallback)
 *   5. fallback string             (caller-provided)
 *
 * @param error    The thrown error (typically AxiosError, but defensively typed)
 * @param fallback Message to use when no better information is available
 */
export function apiErrorMessage(error: unknown, fallback: string): string {
  if (!error) return fallback

  // Axios-shaped error with response.data
  const data = (error as { response?: { data?: unknown } })?.response?.data
  if (data && typeof data === 'object') {
    const d = data as { message?: unknown; error?: unknown }
    if (typeof d.message === 'string' && d.message.trim()) return d.message
    if (typeof d.error === 'string' && d.error.trim()) return d.error
    if (d.error && typeof d.error === 'object') {
      const nested = (d.error as { message?: unknown }).message
      if (typeof nested === 'string' && nested.trim()) return nested
    }
  }

  // Plain Error fallback
  const msg = (error as { message?: unknown })?.message
  if (typeof msg === 'string' && msg.trim() && !/^Request failed with status code/.test(msg)) {
    return msg
  }

  return fallback
}

/**
 * Like apiErrorMessage, but prefers the field-level reasons of a failed
 * validation, whose message only says that the save failed.
 */
export function apiValidationMessage(error: unknown, fallback: string): string {
  const details = (error as { response?: { data?: { error?: { details?: unknown } } } })?.response?.data?.error
    ?.details
  if (Array.isArray(details) && details.length > 0) return details.join('. ')

  return apiErrorMessage(error, fallback)
}
