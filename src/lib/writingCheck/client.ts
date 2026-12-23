import type { CheckResult } from './engine'
import { dialectFor } from './rules'

type Pending = { resolve: (result: CheckResult) => void; reject: (error: Error) => void }

let worker: Worker | null = null
let nextId = 0
const pending = new Map<number, Pending>()

function stop(error: Error) {
  worker?.terminate()
  worker = null
  for (const { reject } of pending.values()) reject(error)
  pending.clear()
}

function start(): Worker {
  const started = new Worker(new URL('./worker.ts', import.meta.url), { type: 'module' })
  started.onmessage = ({ data }: MessageEvent<{ id: number; result?: CheckResult; error?: string }>) => {
    // A failed download stays failed inside the worker, so the next check starts a new one.
    if (!data.result) return stop(new Error(data.error ?? 'Writing check failed'))
    pending.get(data.id)?.resolve(data.result)
    pending.delete(data.id)
  }
  started.onerror = () => stop(new Error('Writing check failed to start'))
  return started
}

/** Checks text in a background thread that every text box shares. The first call downloads the checker. */
export function checkWriting(text: string, dictionary: string[]): Promise<CheckResult> {
  worker ??= start()
  const id = nextId++
  const promise = new Promise<CheckResult>((resolve, reject) => pending.set(id, { resolve, reject }))
  worker.postMessage({ id, text, dictionary, dialect: dialectFor(navigator.language) })
  return promise
}
