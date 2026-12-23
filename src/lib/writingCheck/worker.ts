import { slimBinary } from 'harper.js/slimBinary'
import { createEngine } from './engine'

export interface CheckRequest { id: number; text: string; dictionary: string[]; dialect: number }

let engine: ReturnType<typeof createEngine> | null = null

self.onmessage = async ({ data }: MessageEvent<CheckRequest>) => {
  try {
    engine ??= createEngine(slimBinary, data.dialect)
    self.postMessage({ id: data.id, result: await engine(data.text, data.dictionary) })
  } catch (error) {
    self.postMessage({ id: data.id, error: String(error) })
  }
}
