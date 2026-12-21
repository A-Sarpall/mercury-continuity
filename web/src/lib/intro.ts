import { useState } from 'react'

const SEEN_KEY = 'continuity.introSeen'

/** Optional recorded walkthrough (set at build time). Unset means no video anywhere. */
export const WALKTHROUGH_URL = import.meta.env.VITE_WALKTHROUGH_URL?.trim() || null

/** First-visit introduction: opens by itself once, and again from "About this prototype". */
export function useIntro() {
  const [open, setOpen] = useState(() => typeof localStorage !== 'undefined' && localStorage.getItem(SEEN_KEY) !== '1')
  return {
    open,
    show: () => setOpen(true),
    hide: () => { localStorage.setItem(SEEN_KEY, '1'); setOpen(false) },
  }
}
