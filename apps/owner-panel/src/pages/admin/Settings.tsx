import { useEffect, useRef, useState } from 'react'
import type { ReactNode } from 'react'
import { Building2, MapPin, PackageOpen, Percent, Printer } from 'lucide-react'
import * as L from 'leaflet'
import 'leaflet/dist/leaflet.css'
import markerIconUrl from 'leaflet/dist/images/marker-icon.png'
import markerIconRetinaUrl from 'leaflet/dist/images/marker-icon-2x.png'
import markerShadowUrl from 'leaflet/dist/images/marker-shadow.png'
import { useOutlet } from '@/hooks/useOutlet'
import { useUpdateOutlet } from '@/hooks/queries/useOutlets'
import { supabase } from '@/lib/supabase'
import { PageHeader } from '@/components/ui/PageHeader'
import { NoOutlet } from '@/components/ui/NoOutlet'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { Textarea } from '@/components/ui/textarea'
import { Switch } from '@/components/ui/switch'
import { useToast } from '@/hooks/use-toast'
import { humanizeError } from '@/lib/errorMessage'

type FormState = {
  name: string; address: string; timezone: string; currency: string
  tax: number; service: number; taxActive: boolean; serviceActive: boolean; rounding: number
  paper: '58mm' | '80mm'; autoPrint: boolean; footer: string
  session: number; lowStock: number; autoClose: boolean
}
type GeofenceFormState = {
  latitude: string
  longitude: string
  radiusMeters: string
  enabled: boolean
}
const initial: FormState = { name: '', address: '', timezone: 'Asia/Jakarta', currency: 'IDR', tax: 0, service: 0, taxActive: true, serviceActive: true, rounding: 0, paper: '80mm', autoPrint: false, footer: '', session: 120, lowStock: 5, autoClose: true }
const initialGeofence: GeofenceFormState = { latitude: '', longitude: '', radiusMeters: '120', enabled: true }

L.Icon.Default.mergeOptions({
  iconUrl: markerIconUrl,
  iconRetinaUrl: markerIconRetinaUrl,
  shadowUrl: markerShadowUrl,
})

function LocationMapPicker({
  latitude,
  longitude,
  onSelect,
}: {
  latitude: number | null
  longitude: number | null
  onSelect: (latitude: number, longitude: number) => void
}) {
  const containerRef = useRef<HTMLDivElement>(null)
  const mapRef = useRef<L.Map | null>(null)
  const markerRef = useRef<L.Marker | null>(null)
  const setMarkerRef = useRef<((lat: number, lng: number, notify: boolean) => void) | null>(null)
  const onSelectRef = useRef(onSelect)

  useEffect(() => {
    onSelectRef.current = onSelect
  }, [onSelect])

  useEffect(() => {
    if (!containerRef.current) return
    const map = L.map(containerRef.current).setView([1.5, 110], 4)

    L.tileLayer('https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png', {
      maxZoom: 19,
      attribution: '&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap contributors</a>',
    }).addTo(map)

    const setMarker = (lat: number, lng: number, notify: boolean) => {
      if (!markerRef.current) {
        const marker = L.marker([lat, lng], { draggable: true }).addTo(map)
        marker.on('dragend', () => {
          const point = marker.getLatLng()
          onSelectRef.current(point.lat, point.lng)
        })
        markerRef.current = marker
      } else {
        markerRef.current.setLatLng([lat, lng])
      }

      if (notify) onSelectRef.current(lat, lng)
    }

    setMarkerRef.current = setMarker
    map.on('click', (event) => {
      setMarker(event.latlng.lat, event.latlng.lng, true)
      map.setView(event.latlng, Math.max(map.getZoom(), 16))
    })
    mapRef.current = map

    return () => {
      map.remove()
      mapRef.current = null
      markerRef.current = null
      setMarkerRef.current = null
    }
  }, [])

  useEffect(() => {
    if (latitude === null || longitude === null) {
      markerRef.current?.remove()
      markerRef.current = null
      return
    }
    setMarkerRef.current?.(latitude, longitude, false)
    if (mapRef.current) {
      mapRef.current.setView([latitude, longitude], Math.max(mapRef.current.getZoom(), 16))
    }
  }, [latitude, longitude])

  return <div ref={containerRef} className="h-64 w-full rounded-xl" aria-label="Pilih lokasi toko pada peta" />
}

export default function Settings() {
  const { activeOutlet, activeOutletId } = useOutlet()
  const update = useUpdateOutlet()
  const { toast } = useToast()
  const [form, setForm] = useState<FormState>(initial)
  const [geofenceForm, setGeofenceForm] = useState<GeofenceFormState>(initialGeofence)
  const [geofenceLoading, setGeofenceLoading] = useState(false)
  const [geofenceSaving, setGeofenceSaving] = useState(false)
  const [geofenceReady, setGeofenceReady] = useState(false)
  const [geofenceOutletId, setGeofenceOutletId] = useState<string | null>(null)
  const [geofenceLoadError, setGeofenceLoadError] = useState('')
  const canEditGeofence = geofenceReady && geofenceOutletId === activeOutletId
  const previewLatitude = geofenceForm.latitude.trim() ? Number(geofenceForm.latitude) : null
  const previewLongitude = geofenceForm.longitude.trim() ? Number(geofenceForm.longitude) : null
  const validMapCoordinates = previewLatitude !== null
    && previewLongitude !== null
    && Number.isFinite(previewLatitude)
    && Number.isFinite(previewLongitude)
    && previewLatitude >= -90
    && previewLatitude <= 90
    && previewLongitude >= -180
    && previewLongitude <= 180
  const mapLatitude = validMapCoordinates ? previewLatitude : null
  const mapLongitude = validMapCoordinates ? previewLongitude : null
  const set = <K extends keyof FormState>(key: K, value: FormState[K]) => setForm((old) => ({ ...old, [key]: value }))

  useEffect(() => {
    let cancelled = false
    // eslint-disable-next-line react-hooks/set-state-in-effect
    setGeofenceLoading(true)
    setGeofenceReady(false)
    setGeofenceOutletId(null)
    setGeofenceLoadError('')

    if (!activeOutletId) {
      setGeofenceLoading(false)
      return () => { cancelled = true }
    }

    void (async () => {
      try {
        const { data, error } = await supabase
          .from('store_settings')
          .select('latitude, longitude, radius_meters, geofence_enabled')
          .eq('outlet_id', activeOutletId)
          .maybeSingle()

        if (cancelled) return
        if (error) {
          setGeofenceLoadError(`Gagal memuat pengaturan lokasi: ${humanizeError(error)}`)
          return
        }
        if (!data) {
          setGeofenceLoadError('Pengaturan lokasi belum tersedia. Pastikan migrasi geofencing sudah diterapkan.')
          return
        }

        setGeofenceForm({
          latitude: data.latitude == null ? '' : String(data.latitude),
          longitude: data.longitude == null ? '' : String(data.longitude),
          radiusMeters: String(data.radius_meters),
          enabled: data.geofence_enabled,
        })
        setGeofenceOutletId(activeOutletId)
        setGeofenceReady(true)
      } catch (error) {
        if (!cancelled) setGeofenceLoadError(`Gagal memuat pengaturan lokasi: ${humanizeError(error)}`)
      } finally {
        if (!cancelled) setGeofenceLoading(false)
      }
    })()

    return () => { cancelled = true }
  }, [activeOutletId])

  useEffect(() => {
    if (!activeOutlet) return
    const s = activeOutlet.settings
    // eslint-disable-next-line react-hooks/set-state-in-effect
    setForm({ name: activeOutlet.name, address: activeOutlet.address ?? '', timezone: s.timezone ?? 'Asia/Jakarta', currency: s.currency ?? 'IDR', tax: s.tax_percent ?? 0, service: s.service_charge_percent ?? 0, taxActive: s.tax_active ?? true, serviceActive: (s.service_charge_percent ?? 0) > 0, rounding: s.rounding ?? 0, paper: s.paper_size ?? '80mm', autoPrint: s.auto_print_receipt ?? false, footer: s.receipt_footer ?? '', session: s.table_session_minutes ?? 120, lowStock: s.default_low_stock_threshold ?? 5, autoClose: s.auto_close_out_of_stock ?? true })
  }, [activeOutlet])

  async function save() {
    if (!activeOutlet || !activeOutletId || form.name.trim().length < 2) return
    try {
      await update.mutateAsync({ id: activeOutletId, updates: { name: form.name.trim(), address: form.address.trim() || null, settings: { ...activeOutlet.settings, timezone: form.timezone, currency: form.currency, tax_percent: form.taxActive ? form.tax : 0, service_charge_percent: form.serviceActive ? form.service : 0, tax_active: form.taxActive, rounding: form.rounding, paper_size: form.paper, auto_print_receipt: form.autoPrint, receipt_footer: form.footer, table_session_minutes: form.session, default_low_stock_threshold: form.lowStock, auto_close_out_of_stock: form.autoClose } } })
      toast({ title: 'Pengaturan outlet disimpan' })
    } catch (error) { toast({ title: 'Gagal menyimpan', description: humanizeError(error), variant: 'destructive' }) }
  }

  async function saveGeofence() {
    if (!activeOutletId || !canEditGeofence) return

    const latitude = geofenceForm.latitude.trim() ? Number(geofenceForm.latitude) : null
    const longitude = geofenceForm.longitude.trim() ? Number(geofenceForm.longitude) : null
    const radiusMeters = Number(geofenceForm.radiusMeters)

    if ((latitude === null) !== (longitude === null)) {
      toast({ title: 'Koordinat belum lengkap', description: 'Isi latitude dan longitude, atau kosongkan keduanya.', variant: 'destructive' })
      return
    }
    if (geofenceForm.enabled && (latitude === null || longitude === null)) {
      toast({ title: 'Lokasi toko wajib diisi', description: 'Isi koordinat latitude dan longitude sebelum mengaktifkan geofencing.', variant: 'destructive' })
      return
    }
    if (
      (latitude !== null && (!Number.isFinite(latitude) || latitude < -90 || latitude > 90))
      || (longitude !== null && (!Number.isFinite(longitude) || longitude < -180 || longitude > 180))
    ) {
      toast({ title: 'Koordinat tidak valid', description: 'Latitude harus -90 sampai 90 dan longitude -180 sampai 180.', variant: 'destructive' })
      return
    }
    if (!Number.isInteger(radiusMeters) || radiusMeters < 10 || radiusMeters > 50_000) {
      toast({ title: 'Radius tidak valid', description: 'Radius harus bilangan bulat antara 10 dan 50.000 meter.', variant: 'destructive' })
      return
    }

    setGeofenceSaving(true)
    try {
      const { data, error } = await supabase
        .from('store_settings')
        .update({
          latitude,
          longitude,
          radius_meters: radiusMeters,
          geofence_enabled: geofenceForm.enabled,
        })
        .eq('outlet_id', activeOutletId)
        .select('outlet_id')
        .maybeSingle()
      if (error) throw error
      if (!data) throw new Error('Tidak ada akses untuk mengubah lokasi outlet ini.')
      toast({ title: 'Pengaturan lokasi disimpan' })
    } catch (error) {
      toast({ title: 'Gagal menyimpan lokasi', description: humanizeError(error), variant: 'destructive' })
    } finally {
      setGeofenceSaving(false)
    }
  }

  if (!activeOutletId) return <NoOutlet />
  const cards = [
    { title: 'Profil outlet', icon: Building2, body: <div className="grid gap-4 sm:grid-cols-2"><Field label="Nama outlet"><Input value={form.name} onChange={(e) => set('name', e.target.value)} /></Field><Field label="Mata uang"><Input value={form.currency} readOnly /></Field><Field label="Alamat" wide><Textarea value={form.address} onChange={(e) => set('address', e.target.value)} /></Field><Field label="Zona waktu"><select className="w-full rounded-xl border bg-white px-3" value={form.timezone} onChange={(e) => set('timezone', e.target.value)}><option value="Asia/Jakarta">Asia/Jakarta (WIB)</option><option value="Asia/Makassar">Asia/Makassar (WITA)</option><option value="Asia/Jayapura">Asia/Jayapura (WIT)</option></select></Field></div> },
    { title: 'Pajak dan biaya layanan', icon: Percent, body: <div className="space-y-4"><Toggle label="Aktifkan pajak" checked={form.taxActive} onChange={(v) => set('taxActive', v)}><Input type="number" min={0} max={100} value={form.tax} onChange={(e) => set('tax', Number(e.target.value))} aria-label="Persentase pajak" /></Toggle><Toggle label="Aktifkan biaya layanan" checked={form.serviceActive} onChange={(v) => set('serviceActive', v)}><Input type="number" min={0} max={100} value={form.service} onChange={(e) => set('service', Number(e.target.value))} aria-label="Persentase biaya layanan" /></Toggle><Field label="Pembulatan nominal"><Input type="number" min={0} step={100} value={form.rounding} onChange={(e) => set('rounding', Number(e.target.value))} /></Field></div> },
    { title: 'Cetak struk', icon: Printer, body: <div className="space-y-4"><Field label="Ukuran kertas"><select className="w-full rounded-xl border bg-white px-3" value={form.paper} onChange={(e) => set('paper', e.target.value as FormState['paper'])}><option value="58mm">58 mm</option><option value="80mm">80 mm</option></select></Field><Toggle label="Cetak otomatis setelah pembayaran" checked={form.autoPrint} onChange={(v) => set('autoPrint', v)} /><Field label="Teks bawah struk"><Textarea value={form.footer} onChange={(e) => set('footer', e.target.value)} placeholder="Terima kasih telah berkunjung" /></Field></div> },
    { title: 'Sesi meja dan stok', icon: PackageOpen, body: <div className="space-y-4"><Field label="Masa berlaku sesi meja (menit)"><Input type="number" min={15} value={form.session} onChange={(e) => set('session', Number(e.target.value))} /></Field><Field label="Batas stok rendah bawaan"><Input type="number" min={0} value={form.lowStock} onChange={(e) => set('lowStock', Number(e.target.value))} /></Field><Toggle label="Tutup produk otomatis saat stok 0" checked={form.autoClose} onChange={(v) => set('autoClose', v)} /></div> },
  ]
  return <div className="space-y-6"><PageHeader title="Pengaturan" subtitle="Kelola profil outlet, pajak, struk, sesi meja, dan kebijakan stok."><Button onClick={save} disabled={update.isPending}>{update.isPending ? 'Menyimpan...' : 'Simpan perubahan'}</Button></PageHeader><div className="grid gap-5 xl:grid-cols-2">{cards.map(({ title, icon: Icon, body }) => <section key={title} className="admin-card p-6"><div className="mb-5 flex items-center gap-3"><span className="rounded-xl bg-[#CCFBF1] p-2.5"><Icon className="h-5 w-5 text-[#0F766E]" /></span><h2 className="font-semibold">{title}</h2></div>{body}</section>)}
    <section className="admin-card p-6">
      <div className="mb-5 flex items-center gap-3">
        <span className="rounded-xl bg-[#CCFBF1] p-2.5"><MapPin className="h-5 w-5 text-[#0F766E]" /></span>
        <div><h2 className="font-semibold">Lokasi dan jangkauan pesanan QR</h2><p className="text-sm text-muted-foreground">Atur lokasi toko yang digunakan untuk memeriksa pesanan QR.</p></div>
      </div>
      {geofenceLoadError ? <p role="alert" className="mb-4 rounded-lg bg-red-50 p-3 text-sm text-red-700">{geofenceLoadError}</p> : null}
      <div className="space-y-4">
        <div className="grid gap-4 sm:grid-cols-2">
          <Field label="Latitude toko"><Input type="number" step="any" min={-90} max={90} value={geofenceForm.latitude} onChange={(event) => setGeofenceForm((old) => ({ ...old, latitude: event.target.value }))} placeholder="-6.200000" disabled={!canEditGeofence || geofenceLoading} /></Field>
          <Field label="Longitude toko"><Input type="number" step="any" min={-180} max={180} value={geofenceForm.longitude} onChange={(event) => setGeofenceForm((old) => ({ ...old, longitude: event.target.value }))} placeholder="106.816666" disabled={!canEditGeofence || geofenceLoading} /></Field>
          <Field label="Radius pesanan (meter)"><Input type="number" step={1} min={10} max={50_000} value={geofenceForm.radiusMeters} onChange={(event) => setGeofenceForm((old) => ({ ...old, radiusMeters: event.target.value }))} disabled={!canEditGeofence || geofenceLoading} /></Field>
        </div>
        <p className="text-sm text-muted-foreground">Klik titik lokasi toko pada peta atau geser pin. Peta awal menampilkan Asia Tenggara; koordinat akan terisi otomatis.</p>
        <div className="overflow-hidden rounded-xl border bg-muted">
          <LocationMapPicker
            latitude={mapLatitude}
            longitude={mapLongitude}
            onSelect={(latitude, longitude) => setGeofenceForm((old) => ({
              ...old,
              latitude: latitude.toFixed(6),
              longitude: longitude.toFixed(6),
            }))}
          />
        </div>
        <div className="flex items-center justify-between gap-4 rounded-xl border p-4">
          <div><p className="text-sm font-medium">Aktifkan pembatasan lokasi</p><p className="text-sm text-muted-foreground">Pesanan QR hanya diterima dalam radius yang ditentukan.</p></div>
          <Switch checked={geofenceForm.enabled} onCheckedChange={(enabled) => setGeofenceForm((old) => ({ ...old, enabled }))} aria-label="Aktifkan pembatasan lokasi" disabled={!canEditGeofence || geofenceLoading} />
        </div>
        <div className="flex justify-end">
          <Button onClick={saveGeofence} disabled={!canEditGeofence || geofenceLoading || geofenceSaving}>
            {geofenceLoading ? 'Memuat lokasi...' : geofenceSaving ? 'Menyimpan lokasi...' : 'Simpan lokasi'}
          </Button>
        </div>
      </div>
    </section>
  </div></div>
}

function Field({ label, children, wide = false }: { label: string; children: ReactNode; wide?: boolean }) { return <label className={wide ? 'block sm:col-span-2' : 'block'}><span className="mb-1.5 block text-sm font-medium">{label}</span>{children}</label> }
function Toggle({ label, checked, onChange, children }: { label: string; checked: boolean; onChange: (value: boolean) => void; children?: ReactNode }) { return <div className="flex min-h-16 items-center justify-between gap-4 rounded-xl border p-4"><div className="flex-1"><p className="text-sm font-medium">{label}</p>{children && <div className="mt-2 max-w-36">{children}</div>}</div><Switch checked={checked} onCheckedChange={onChange} aria-label={label} /></div> }
