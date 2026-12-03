> Deployment menu pelanggan menggunakan Cloudflare Workers. Ikuti
> [WORKERS_DEPLOY.md](../../WORKERS_DEPLOY.md); instruksi Pages lama tidak berlaku.

## Geofencing pesanan QR

Checkout meminta lokasi GPS presisi, lalu mengirim pesanan ke Edge Function
`create-order`. Function memeriksa lokasi dan akurasi di server sebelum
memanggil RPC database yang sudah menghitung ulang harga, opsi, pajak, dan
promo dari data katalog. Jangan mengaktifkan kembali pemanggilan RPC checkout
langsung dari browser.

Pesanan yang lolos tetap berstatus `draft` di database (status antrean yang
menunggu kasir); dashboard kasir/dapur hanya memprosesnya setelah diterima.
GPS palsu tidak dapat dicegah sepenuhnya, sehingga penerimaan kasir tetap
menjadi mitigasi tambahan.

### Deploy

Jalankan dari root repository dan gunakan project ref Supabase yang benar:

```sh
supabase db push --workdir apps --project-ref <PROJECT_REF>
supabase functions deploy create-order --workdir apps --project-ref <PROJECT_REF>
```

Function memakai `SUPABASE_URL` dan `SUPABASE_SERVICE_ROLE_KEY` dari environment
Edge Functions Supabase. Pastikan keduanya tersedia di project; service-role
key hanya boleh berada di server dan tidak boleh dimasukkan ke aplikasi web.
Function membatasi CORS ke `https://qrordering.my.id` dan
`https://menu.qrordering.my.id`. Tambahkan origin staging secara eksplisit di
`apps/supabase/functions/create-order/index.ts` bila diperlukan.

### Atur lokasi toko dari dashboard

Buka owner-panel, pilih outlet, lalu masuk ke **Pengaturan → Lokasi dan
jangkauan pesanan QR**. Isi latitude, longitude, dan radius, kemudian tekan
**Simpan lokasi**. Owner dapat memilih outlet; admin/manajer hanya dapat
mengubah outlet yang ditugaskan kepadanya. Koordinat bisa dilihat di Google
Maps dengan klik kanan pada lokasi toko.

Jika bagian ini belum muncul atau pengaturan belum tersedia, pastikan migrasi
sudah diterapkan dan pengguna memiliki akses owner/admin/manajer. Pengaturan
yang sama juga dapat diubah lewat Supabase SQL Editor sebagai alternatif.
Ganti placeholder outlet dan koordinat pada perintah berikut:

```sql
UPDATE public.store_settings
SET latitude = -6.200000,
    longitude = 106.816666,
    radius_meters = 120,
    geofence_enabled = TRUE
WHERE outlet_id = '<OUTLET_UUID>';
```

Radius awal adalah 120 meter. Untuk sementara mematikan pembatasan lokasi pada
outlet tertentu, set `geofence_enabled = FALSE`. Jika koordinat belum diisi,
checkout akan ditolak saat geofence aktif.

### Checklist uji manual

- [ ] Dari dalam radius, kirim pesanan; pastikan muncul pada antrean kasir sebagai
  `draft` dan perlu diterima kasir sebelum diproses.
- [ ] Dari luar radius, gunakan DevTools > Sensors untuk mengganti koordinat;
  pastikan checkout ditolak dan menampilkan jarak perkiraan.
- [ ] Tolak izin lokasi; pastikan petunjuk iPhone Safari dan Android Chrome tampil.
- [ ] Matikan layanan lokasi/GPS, lalu simulasikan lokasi yang tidak tersedia dan
  timeout; pastikan pesan menjelaskan cara mencoba kembali.
- [ ] Uji lokasi dengan akurasi lebih dari 150 meter; pastikan diminta mengaktifkan
  GPS presisi.
- [ ] Coba `INSERT` langsung ke `orders`/`order_items` menggunakan REST API dan
  anon key; permintaan harus ditolak oleh privilege/RLS.
- [ ] Uji situs HTTPS di iPhone Safari dan Android Chrome, termasuk izin lokasi
  presisi.
- [ ] Pastikan percobaan melebihi lima per menit per IP/meja mendapat HTTP 429.

Geolocation browser hanya bekerja pada secure context (HTTPS atau localhost).
`_headers` mengizinkan geolocation untuk origin situs sendiri.
