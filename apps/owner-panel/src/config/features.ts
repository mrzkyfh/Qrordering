// Instalasi saat ini hanya memakai satu outlet. Struktur multi-outlet tetap
// dipertahankan dan dapat diaktifkan kembali tanpa migrasi data dengan
// VITE_ENABLE_OUTLET_SWITCHER=true pada build environment.
export const ENABLE_OUTLET_SWITCHER =
  import.meta.env.VITE_ENABLE_OUTLET_SWITCHER === 'true'
