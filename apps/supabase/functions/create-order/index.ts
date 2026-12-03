import { serve } from 'https://deno.land/std@0.168.0/http/server.ts'
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2'

const allowedOrigins = new Set([
  'https://qrordering.my.id',
  'https://menu.qrordering.my.id',
])
const maxBodyBytes = 64 * 1024
const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i
const earthRadiusMeters = 6_371_000
const maxLocationAccuracyMeters = 150

type JsonRecord = Record<string, unknown>

function isRecord(value: unknown): value is JsonRecord {
  return value !== null && typeof value === 'object' && !Array.isArray(value)
}

function corsHeaders(origin: string) {
  return {
    'Access-Control-Allow-Origin': origin,
    'Access-Control-Allow-Headers':
      'authorization, x-client-info, apikey, content-type',
    'Access-Control-Allow-Methods': 'POST, OPTIONS',
    'Access-Control-Max-Age': '86400',
    'Cache-Control': 'no-store',
    'Content-Type': 'application/json; charset=utf-8',
    'Vary': 'Origin',
    'X-Content-Type-Options': 'nosniff',
  }
}

function jsonResponse(
  body: JsonRecord,
  status: number,
  headers: Record<string, string>,
) {
  return new Response(JSON.stringify(body), { status, headers })
}

async function readJsonBody(req: Request): Promise<JsonRecord> {
  const declaredLength = Number(req.headers.get('content-length') ?? '0')
  if (Number.isFinite(declaredLength) && declaredLength > maxBodyBytes) {
    throw new RangeError('Ukuran pesanan terlalu besar.')
  }

  const raw = await req.text()
  if (new TextEncoder().encode(raw).byteLength > maxBodyBytes) {
    throw new RangeError('Ukuran pesanan terlalu besar.')
  }

  let parsed: unknown
  try {
    parsed = JSON.parse(raw)
  } catch {
    throw new TypeError('Format pesanan tidak valid.')
  }
  if (!isRecord(parsed)) throw new TypeError('Format pesanan tidak valid.')
  return parsed
}

function validCoordinate(value: unknown, min: number, max: number): value is number {
  return typeof value === 'number' && Number.isFinite(value) && value >= min && value <= max
}

function haversineMeters(
  latitudeA: number,
  longitudeA: number,
  latitudeB: number,
  longitudeB: number,
) {
  const toRadians = (degrees: number) => degrees * Math.PI / 180
  const deltaLatitude = toRadians(latitudeB - latitudeA)
  const deltaLongitude = toRadians(longitudeB - longitudeA)
  const a =
    Math.sin(deltaLatitude / 2) ** 2 +
    Math.cos(toRadians(latitudeA)) *
      Math.cos(toRadians(latitudeB)) *
      Math.sin(deltaLongitude / 2) ** 2
  const boundedA = Math.min(1, Math.max(0, a))
  return earthRadiusMeters * 2 *
    Math.atan2(Math.sqrt(boundedA), Math.sqrt(1 - boundedA))
}

async function hashClientIp(req: Request, secret: string) {
  const forwardedIp = req.headers.get('cf-connecting-ip')
    ?? req.headers.get('x-real-ip')
    ?? req.headers.get('x-forwarded-for')?.split(',')[0]?.trim()
    ?? 'unknown'
  const encoder = new TextEncoder()
  const key = await crypto.subtle.importKey(
    'raw',
    encoder.encode(secret),
    { name: 'HMAC', hash: 'SHA-256' },
    false,
    ['sign'],
  )
  const digest = await crypto.subtle.sign('HMAC', key, encoder.encode(forwardedIp))
  return [...new Uint8Array(digest)]
    .map((byte) => byte.toString(16).padStart(2, '0'))
    .join('')
}

function validateOrder(body: JsonRecord) {
  const outletId = typeof body.outlet_id === 'string' ? body.outlet_id : ''
  const tableId = typeof body.table_id === 'string' ? body.table_id : ''
  const tableToken = typeof body.table_token === 'string' ? body.table_token : ''
  const customerName = typeof body.customer_name === 'string'
    ? body.customer_name.trim()
    : ''
  const requestId = typeof body.request_id === 'string' ? body.request_id : ''
  const lat = body.lat
  const lng = body.lng
  const accuracy = body.accuracy

  if (!uuidPattern.test(outletId) || !uuidPattern.test(tableId)) {
    throw new TypeError('Outlet atau meja tidak valid. Silakan scan ulang QR.')
  }
  if (!uuidPattern.test(requestId)) {
    throw new TypeError('Permintaan pesanan tidak valid. Silakan coba kembali.')
  }
  if (!tableToken || tableToken.length > 256) {
    throw new TypeError('Token QR meja tidak valid. Silakan scan ulang QR.')
  }
  if (!customerName || customerName.length > 200) {
    throw new TypeError('Nama pemesan wajib diisi dan maksimal 200 karakter.')
  }
  if (!Array.isArray(body.items) || body.items.length === 0 || body.items.length > 50) {
    throw new TypeError('Keranjang kosong atau jumlah item tidak valid.')
  }
  if (!validCoordinate(lat, -90, 90) || !validCoordinate(lng, -180, 180)) {
    throw new TypeError('Lokasi tidak valid. Aktifkan GPS lalu coba kembali.')
  }
  if (typeof accuracy !== 'number' || !Number.isFinite(accuracy) || accuracy < 0) {
    throw new TypeError('Akurasi lokasi tidak valid. Aktifkan GPS presisi.')
  }

  const items = body.items.map((rawItem, index) => {
    if (!isRecord(rawItem)) {
      throw new TypeError(`Data item ke-${index + 1} tidak valid.`)
    }
    if (
      typeof rawItem.menu_item_id !== 'string'
      || !uuidPattern.test(rawItem.menu_item_id)
      || !Number.isInteger(rawItem.quantity)
      || (rawItem.quantity as number) < 1
      || (rawItem.quantity as number) > 100
    ) {
      throw new TypeError(`Menu atau jumlah item ke-${index + 1} tidak valid.`)
    }

    const notes = rawItem.notes == null ? null : rawItem.notes
    if (notes !== null && (typeof notes !== 'string' || notes.length > 1000)) {
      throw new TypeError(`Catatan item ke-${index + 1} tidak valid.`)
    }

    const rawOptions = rawItem.options ?? []
    if (!Array.isArray(rawOptions) || rawOptions.length > 30) {
      throw new TypeError(`Pilihan tambahan item ke-${index + 1} tidak valid.`)
    }
    const options = rawOptions.map((rawOption) => {
      if (
        !isRecord(rawOption)
        || typeof rawOption.menu_extra_option_id !== 'string'
        || !uuidPattern.test(rawOption.menu_extra_option_id)
        || typeof rawOption.extra_name !== 'string'
        || rawOption.extra_name.length > 200
        || typeof rawOption.option_name !== 'string'
        || rawOption.option_name.length > 200
      ) {
        throw new TypeError(`Pilihan tambahan item ke-${index + 1} tidak valid.`)
      }

      // Price fields from the browser are deliberately omitted. The database
      // RPC looks up menu and option prices from the catalog.
      return {
        menu_extra_option_id: rawOption.menu_extra_option_id,
        extra_name: rawOption.extra_name,
        option_name: rawOption.option_name,
      }
    })

    return {
      menu_item_id: rawItem.menu_item_id,
      quantity: rawItem.quantity,
      notes,
      options,
    }
  })

  const optionalString = (key: string, maxLength: number) => {
    const value = body[key]
    if (value == null || value === '') return null
    if (typeof value !== 'string' || value.length > maxLength) {
      throw new TypeError(`Data ${key} tidak valid.`)
    }
    return value
  }
  const productPromoId = optionalString('product_promo_id', 36)
  if (productPromoId !== null && !uuidPattern.test(productPromoId)) {
    throw new TypeError('Promo produk tidak valid.')
  }

  return {
    outletId,
    tableId,
    tableToken,
    customerName,
    requestId,
    lat,
    lng,
    accuracy,
    items,
    notes: optionalString('notes', 1000),
    promoCode: optionalString('promo_code', 100),
    memberPhone: optionalString('member_phone', 40),
    productPromoId,
  }
}

function publicOrderError(code: string | undefined) {
  switch (code) {
    case '42501':
      return {
        status: 403,
        code: 'INVALID_QR',
        message: 'QR meja tidak valid atau sudah tidak aktif. Silakan scan ulang.',
      }
    case '55000':
      return {
        status: 409,
        code: 'ORDERING_CLOSED',
        message: 'Pesanan online sedang tutup. Silakan panggil petugas.',
      }
    case '23505':
      return {
        status: 409,
        code: 'DUPLICATE_ORDER',
        message: 'Pesanan sepertinya sudah terkirim. Periksa status pesanan Anda.',
      }
    case '22023':
      return {
        status: 400,
        code: 'INVALID_ORDER',
        message: 'Data pesanan, pilihan menu, atau promo tidak valid. Periksa kembali.',
      }
    default:
      return {
        status: 500,
        code: 'ORDER_FAILED',
        message: 'Pesanan belum dapat diproses. Silakan coba lagi atau panggil petugas.',
      }
  }
}

serve(async (req: Request) => {
  const origin = req.headers.get('origin')
  if (!origin || !allowedOrigins.has(origin)) {
    return new Response('Origin tidak diizinkan.', { status: 403 })
  }

  const headers = corsHeaders(origin)
  if (req.method === 'OPTIONS') return new Response('ok', { headers })
  if (req.method !== 'POST') {
    return jsonResponse(
      { code: 'METHOD_NOT_ALLOWED', message: 'Metode permintaan tidak didukung.' },
      405,
      headers,
    )
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL')
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')
  if (!supabaseUrl || !serviceRoleKey) {
    console.error('create-order: Supabase service configuration is missing')
    return jsonResponse(
      { code: 'SERVICE_UNAVAILABLE', message: 'Layanan pesanan sedang bermasalah.' },
      503,
      headers,
    )
  }

  const supabase = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  })
  let order: ReturnType<typeof validateOrder>
  try {
    const body = await readJsonBody(req)
    order = validateOrder(body)
  } catch (error) {
    const tooLarge = error instanceof RangeError
    return jsonResponse(
      {
        code: tooLarge ? 'PAYLOAD_TOO_LARGE' : 'INVALID_REQUEST',
        message: error instanceof Error ? error.message : 'Data pesanan tidak valid.',
      },
      tooLarge ? 413 : 400,
      headers,
    )
  }

  const { data: table, error: tableError } = await supabase
    .from('restaurant_tables')
    .select('table_number')
    .eq('id', order.tableId)
    .eq('outlet_id', order.outletId)
    .maybeSingle()
  if (tableError || !table) {
    return jsonResponse(
      { code: 'INVALID_QR', message: 'QR meja tidak valid. Silakan scan ulang.' },
      400,
      headers,
    )
  }

  const attemptId = crypto.randomUUID()
  let ipHash: string
  try {
    ipHash = await hashClientIp(req, serviceRoleKey)
  } catch (error) {
    console.error('create-order: unable to hash client address', error)
    return jsonResponse(
      { code: 'SERVICE_UNAVAILABLE', message: 'Layanan pesanan sedang bermasalah.' },
      503,
      headers,
    )
  }

  const { data: allowed, error: rateError } = await supabase.rpc(
    'begin_qr_order_attempt',
    {
      p_attempt_id: attemptId,
      p_outlet_id: order.outletId,
      p_table_id: order.tableId,
      p_table_number: table.table_number ?? '',
      p_ip_hash: ipHash,
      p_latitude: order.lat,
      p_longitude: order.lng,
      p_accuracy_meters: order.accuracy,
    },
  )
  if (rateError) {
    console.error('create-order: rate-limit check failed', rateError.code)
    return jsonResponse(
      { code: 'SERVICE_UNAVAILABLE', message: 'Layanan pesanan sedang bermasalah.' },
      503,
      headers,
    )
  }
  if (allowed !== true) {
    return jsonResponse(
      {
        code: 'RATE_LIMITED',
        message: 'Terlalu banyak percobaan. Tunggu satu menit lalu coba kembali.',
      },
      429,
      headers,
    )
  }

  const finishAttempt = async (
    reason: string,
    distanceMeters: number | null,
    orderId: string | null = null,
  ) => {
    const { error } = await supabase
      .from('order_attempt_logs')
      .update({
        reason,
        distance_meters: distanceMeters,
        order_id: orderId,
      })
      .eq('attempt_id', attemptId)
    if (error) console.error('create-order: attempt audit update failed', error.code)
  }

  const { data: settings, error: settingsError } = await supabase
    .from('store_settings')
    .select('latitude, longitude, radius_meters, geofence_enabled')
    .eq('outlet_id', order.outletId)
    .maybeSingle()
  if (settingsError) {
    await finishAttempt('STORE_SETTINGS_ERROR', null)
    console.error('create-order: store settings query failed', settingsError.code)
    return jsonResponse(
      { code: 'SERVICE_UNAVAILABLE', message: 'Lokasi toko belum dapat diverifikasi.' },
      503,
      headers,
    )
  }
  if (!settings) {
    await finishAttempt('STORE_LOCATION_NOT_CONFIGURED', null)
    return jsonResponse(
      { code: 'STORE_LOCATION_NOT_CONFIGURED', message: 'Lokasi toko belum dikonfigurasi.' },
      503,
      headers,
    )
  }

  let distanceMeters: number | null = null
  if (
    settings.latitude !== null
    && settings.latitude !== undefined
    && settings.longitude !== null
    && settings.longitude !== undefined
  ) {
    distanceMeters = haversineMeters(
      order.lat,
      order.lng,
      Number(settings.latitude),
      Number(settings.longitude),
    )
  }

  if (settings.geofence_enabled) {
    if (distanceMeters === null || !Number.isFinite(Number(settings.radius_meters))) {
      await finishAttempt('STORE_LOCATION_NOT_CONFIGURED', distanceMeters)
      return jsonResponse(
        {
          code: 'STORE_LOCATION_NOT_CONFIGURED',
          message: 'Lokasi toko belum dikonfigurasi. Silakan panggil petugas.',
        },
        503,
        headers,
      )
    }

    // Fake GPS cannot be fully prevented. New QR orders remain draft and must
    // be explicitly accepted by the cashier as a second line of defense.
    if (order.accuracy > maxLocationAccuracyMeters) {
      await finishAttempt('LOW_ACCURACY', distanceMeters)
      return jsonResponse(
        {
          code: 'LOW_ACCURACY',
          message: 'Lokasi belum cukup akurat. Aktifkan GPS presisi lalu coba lagi.',
          distance_meters: Math.round(distanceMeters),
        },
        403,
        headers,
      )
    }

    if (distanceMeters > Number(settings.radius_meters)) {
      await finishAttempt('OUT_OF_RANGE', distanceMeters)
      return jsonResponse(
        {
          code: 'OUT_OF_RANGE',
          message: 'Lokasi Anda berada di luar jangkauan toko.',
          distance_meters: Math.round(distanceMeters),
          radius_meters: Number(settings.radius_meters),
        },
        403,
        headers,
      )
    }
  }

  const { data: created, error: orderError } = await supabase.rpc(
    'submit_qr_order',
    {
      p_outlet_id: order.outletId,
      p_table_id: order.tableId,
      p_items: order.items,
      p_table_token: order.tableToken,
      p_customer_name: order.customerName,
      p_notes: order.notes,
      p_promo_code: order.promoCode,
      p_member_phone: order.memberPhone,
      p_request_id: order.requestId,
      p_product_promo_id: order.productPromoId,
    },
  )

  if (orderError || !created?.order_id || !created?.order_number || !created?.access_token) {
    await finishAttempt('ORDER_REJECTED', distanceMeters)
    if (orderError) {
      console.error('create-order: order RPC failed', orderError.code)
      const failure = publicOrderError(orderError.code)
      const dbMessage = typeof orderError.message === 'string'
        ? orderError.message
        : ''
      const message = orderError.code === '55000'
        ? dbMessage || failure.message
        : failure.message
      return jsonResponse(
        { code: failure.code, message },
        failure.status,
        headers,
      )
    }
    console.error('create-order: order RPC returned an incomplete response')
    return jsonResponse(
      { code: 'ORDER_FAILED', message: 'Pesanan belum dapat diproses. Silakan coba lagi.' },
      500,
      headers,
    )
  }

  await finishAttempt('ACCEPTED', distanceMeters, created.order_id)
  return jsonResponse(created as JsonRecord, 201, headers)
})
