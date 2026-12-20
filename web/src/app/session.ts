import { createSlice, type PayloadAction } from '@reduxjs/toolkit'

const KEY = 'continuity.persona'
const GUIDE_KEY = 'continuity.guideHidden'
const stored = (k: string) => (typeof localStorage !== 'undefined' ? localStorage.getItem(k) : null)
const initial = stored(KEY) || 'halcyon-priya'

const session = createSlice({
  name: 'session',
  initialState: { persona: initial, simOpen: false, guideHidden: stored(GUIDE_KEY) === '1', landing: null as string | null },
  reducers: {
    setPersona(state, action: PayloadAction<string>) {
      state.persona = action.payload
      localStorage.setItem(KEY, action.payload)
    },
    /** Switch persona and open a page in its interface. Shell navigates once the persona is loaded. */
    switchTo(state, action: PayloadAction<{ persona: string; path: string }>) {
      state.persona = action.payload.persona
      state.landing = action.payload.path
      localStorage.setItem(KEY, action.payload.persona)
    },
    landed(state) {
      state.landing = null
    },
    setGuideHidden(state, action: PayloadAction<boolean>) {
      state.guideHidden = action.payload
      localStorage.setItem(GUIDE_KEY, action.payload ? '1' : '0')
    },
    toggleSim(state, action: PayloadAction<boolean | undefined>) {
      state.simOpen = action.payload ?? !state.simOpen
    },
  },
})

export const { setPersona, switchTo, landed, setGuideHidden, toggleSim } = session.actions
export default session.reducer
