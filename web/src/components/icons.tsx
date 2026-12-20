// Minimal stroke icon set (24px grid, 1.6 stroke). Inline SVG, no icon font, no emoji.
import type { SVGProps } from 'react'

type P = SVGProps<SVGSVGElement> & { size?: number }
const base = ({ size = 16, ...rest }: P) => ({
  width: size, height: size, viewBox: '0 0 24 24', fill: 'none', stroke: 'currentColor',
  strokeWidth: 1.6, strokeLinecap: 'round' as const, strokeLinejoin: 'round' as const, 'aria-hidden': true, ...rest,
})

export const IconHome = (p: P) => <svg {...base(p)}><path d="M4 10.5 12 4l8 6.5V20h-5v-6H9v6H4z" /></svg>
export const IconAlert = (p: P) => <svg {...base(p)}><path d="M12 4 2.8 19.5h18.4z" /><path d="M12 10v4.5M12 17.2v.1" /></svg>
export const IconList = (p: P) => <svg {...base(p)}><path d="M8 6h12M8 12h12M8 18h12M4 6h.01M4 12h.01M4 18h.01" /></svg>
export const IconCopy = (p: P) => <svg {...base(p)}><rect x="8" y="8" width="12" height="12" rx="2" /><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2" /></svg>
export const IconCheckList = (p: P) => <svg {...base(p)}><path d="m4 7 2 2 3-3M4 15l2 2 3-3M12 8h8M12 16h8" /></svg>
export const IconGauge = (p: P) => <svg {...base(p)}><path d="M4 18a8 8 0 1 1 16 0" /><path d="m12 18 4-6" /></svg>
export const IconBuilding = (p: P) => <svg {...base(p)}><path d="M5 20V5a1 1 0 0 1 1-1h8a1 1 0 0 1 1 1v15M15 10h3a1 1 0 0 1 1 1v9M3 20h18M8 8h3M8 12h3M8 16h3" /></svg>
export const IconInbox = (p: P) => <svg {...base(p)}><path d="M4 13h4l1.5 2.5h5L16 13h4M5.5 5h13L21 13v5a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1v-5z" /></svg>
export const IconHistory = (p: P) => <svg {...base(p)}><path d="M3 12a9 9 0 1 0 3-6.7L3 8" /><path d="M3 3v5h5M12 7v5l3 2" /></svg>
export const IconWebhook = (p: P) => <svg {...base(p)}><path d="M9 7.5a3 3 0 1 1 4.5 2.6L16 15M6.5 17a3 3 0 1 1 1-5.8L10 15.5h7M17 12.5a3 3 0 1 1-1.2 5.8" /></svg>
export const IconPlay = (p: P) => <svg {...base(p)}><path d="M7 5v14l11-7z" /></svg>
export const IconReset = (p: P) => <svg {...base(p)}><path d="M4 12a8 8 0 1 0 2.4-5.7L4 8.5" /><path d="M4 4v4.5h4.5" /></svg>
export const IconX = (p: P) => <svg {...base(p)}><path d="M6 6l12 12M18 6 6 18" /></svg>
export const IconCheck = (p: P) => <svg {...base(p)}><path d="m5 12.5 4.5 4.5L19 7.5" /></svg>
export const IconChevron = (p: P) => <svg {...base(p)}><path d="m9 6 6 6-6 6" /></svg>
export const IconSend = (p: P) => <svg {...base(p)}><path d="M5 12h14M13 6l6 6-6 6" /></svg>
export const IconSearch = (p: P) => <svg {...base(p)}><circle cx="11" cy="11" r="6.5" /><path d="m20 20-4.2-4.2" /></svg>
export const IconInfo = (p: P) => <svg {...base(p)}><circle cx="12" cy="12" r="9" /><path d="M12 11v5M12 8h.01" /></svg>
export const IconFlask = (p: P) => <svg {...base(p)}><path d="M9 3h6M10 3v6L4.5 18.5A1.6 1.6 0 0 0 5.9 21h12.2a1.6 1.6 0 0 0 1.4-2.5L14 9V3" /><path d="M7 15h10" /></svg>
export const IconArrowIn = (p: P) => <svg {...base(p)}><path d="M17 7 7 17M7 9v8h8" /></svg>
export const IconArrowOut = (p: P) => <svg {...base(p)}><path d="M7 17 17 7M9 7h8v8" /></svg>
