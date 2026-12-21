/// <reference types="vite/client" />

interface ImportMetaEnv {
  /** Where the API lives. Default '/api' (Vite dev proxy). The hosted demo sets the backend's https URL + '/api'. */
  readonly VITE_API_URL?: string
  /** '1' in the hosted demo: each visitor gets a private world. */
  readonly VITE_PUBLIC_DEMO?: string
  /** Optional recorded walkthrough: an .mp4/.webm URL or an embeddable player URL. Unset = no video anywhere. */
  readonly VITE_WALKTHROUGH_URL?: string
}

interface ImportMeta {
  readonly env: ImportMetaEnv
}
