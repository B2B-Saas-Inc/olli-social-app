// Undo and redo for the design editor. The history holds whole definitions, so
// every edit, in whatever size is on show, is one step back.
//
// Edits of the same kind in quick succession (typing a number, nudging with
// the arrow keys) are one step, and so is a whole drag: give them the same
// `key`, and call `seal` when the drag ends so the next edit starts a new step.

export const HISTORY_LIMIT = 50
/** Edits with the same key closer together than this (ms) are one step. */
export const COALESCE_MS = 1000

export interface History<T> {
  past: T[]
  present: T
  future: T[]
  /** What is stored on the server: the editor is clean while the present is this. */
  saved: T
  /** The key and time of the last edit, for joining the next one to it. */
  key: string | null
  at: number
}

export interface PushOptions {
  /** Edits with the same key join into one step. Without one, every edit is a step. */
  key?: string
  /** Joins edits however long apart, until the history is sealed: for a drag. */
  hold?: boolean
  now?: number
  limit?: number
}

export function createHistory<T>(initial: T): History<T> {
  return { past: [], present: initial, future: [], saved: initial, key: null, at: 0 }
}

export function isDirty<T>(history: History<T>): boolean {
  return history.present !== history.saved
}

export const canUndo = <T>(history: History<T>): boolean => history.past.length > 0
export const canRedo = <T>(history: History<T>): boolean => history.future.length > 0

/** Records an edit. The same value as now changes nothing; a new edit drops anything that could be redone. */
export function push<T>(history: History<T>, next: T, options: PushOptions = {}): History<T> {
  if (next === history.present) return history
  const now = options.now ?? Date.now()
  const limit = options.limit ?? HISTORY_LIMIT
  const joins = options.key !== undefined
    && options.key === history.key
    && history.past.length > 0
    && (options.hold || now - history.at < COALESCE_MS)

  const past = joins ? history.past : [...history.past, history.present].slice(-limit)
  return { ...history, past, present: next, future: [], key: options.key ?? null, at: now }
}

/** Ends the current run of joined edits, so the next edit is a step of its own. */
export function seal<T>(history: History<T>): History<T> {
  return history.key === null ? history : { ...history, key: null }
}

export function undo<T>(history: History<T>): History<T> {
  const previous = history.past[history.past.length - 1]
  if (previous === undefined) return history
  return {
    ...history, past: history.past.slice(0, -1), present: previous, future: [history.present, ...history.future], key: null,
  }
}

export function redo<T>(history: History<T>): History<T> {
  const [next, ...rest] = history.future
  if (next === undefined) return history
  return { ...history, past: [...history.past, history.present].slice(-HISTORY_LIMIT), present: next, future: rest, key: null }
}
