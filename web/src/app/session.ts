import { createSlice, type PayloadAction } from '@reduxjs/toolkit'

const KEY = 'continuity.persona'
const initial = (typeof localStorage !== 'undefined' && localStorage.getItem(KEY)) || 'halcyon-priya'

const session = createSlice({
  name: 'session',
  initialState: { persona: initial, simOpen: false },
  reducers: {
    setPersona(state, action: PayloadAction<string>) {
      state.persona = action.payload
      localStorage.setItem(KEY, action.payload)
    },
    toggleSim(state, action: PayloadAction<boolean | undefined>) {
      state.simOpen = action.payload ?? !state.simOpen
    },
  },
})

export const { setPersona, toggleSim } = session.actions
export default session.reducer
