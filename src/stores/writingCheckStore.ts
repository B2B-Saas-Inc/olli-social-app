import { create } from 'zustand'
import { persist } from 'zustand/middleware'

interface WritingCheckState {
  on: boolean
  /** Words this person added. */
  dictionary: string[]
  setOn: (on: boolean) => void
  addWord: (word: string) => void
}

const savesData = () => (navigator as Navigator & { connection?: { saveData?: boolean } }).connection?.saveData === true

// Kept in this browser, because turning it on costs this device a download of about 8 MB.
export const useWritingCheckStore = create<WritingCheckState>()(
  persist(
    (set) => ({
      on: !savesData(),
      dictionary: [],
      setOn: (on) => set({ on }),
      addWord: (word) => set((s) => (s.dictionary.includes(word) ? s : { dictionary: [...s.dictionary, word] })),
    }),
    { name: 'olli:writing-check' },
  ),
)
