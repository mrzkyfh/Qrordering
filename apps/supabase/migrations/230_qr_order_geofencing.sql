-- Geofence customer QR checkout per outlet. Coordinates must be configured
-- before geofence-enabled QR orders can be submitted.
CREATE TABLE public.store_settings (
  outlet_id UUID PRIMARY KEY REFERENCES public.outlets(id) ON DELETE CASCADE,
  latitude DOUBLE PRECISION,
  longitude DOUBLE PRECISION,
  radius_meters INTEGER NOT NULL DEFAULT 120
    CHECK (radius_meters BETWEEN 10 AND 50000),
  geofence_enabled BOOLEAN NOT NULL DEFAULT TRUE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  CONSTRAINT store_settings_coordinate_pair CHECK (
    (latitude IS NULL AND longitude IS NULL)
    OR (
      latitude IS NOT NULL
      AND longitude IS NOT NULL
      AND latitude BETWEEN -90 AND 90
      AND longitude BETWEEN -180 AND 180
    )
  )
);

DROP TRIGGER IF EXISTS trg_store_settings_updated_at ON public.store_settings;
CREATE TRIGGER trg_store_settings_updated_at
  BEFORE UPDATE ON public.store_settings
  FOR EACH ROW
  EXECUTE FUNCTION public.update_updated_at();

ALTER TABLE public.store_settings ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.store_settings FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.store_settings TO service_role;

DROP POLICY IF EXISTS store_settings_select ON public.store_settings;
CREATE POLICY store_settings_select ON public.store_settings
  FOR SELECT TO authenticated
  USING (public.is_owner() OR outlet_id = public.auth_outlet_id());

DROP POLICY IF EXISTS store_settings_update ON public.store_settings;
CREATE POLICY store_settings_update ON public.store_settings
  FOR UPDATE TO authenticated
  USING (
    public.is_owner()
    OR (public.auth_rank() >= 2 AND outlet_id = public.auth_outlet_id())
  )
  WITH CHECK (
    public.is_owner()
    OR (public.auth_rank() >= 2 AND outlet_id = public.auth_outlet_id())
  );
GRANT SELECT, UPDATE ON public.store_settings TO authenticated;

CREATE TABLE public.order_attempt_logs (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  attempt_id UUID NOT NULL UNIQUE,
  outlet_id UUID REFERENCES public.outlets(id) ON DELETE SET NULL,
  table_id UUID REFERENCES public.restaurant_tables(id) ON DELETE SET NULL,
  table_number TEXT NOT NULL DEFAULT '',
  ip_hash TEXT NOT NULL CHECK (ip_hash ~ '^[0-9a-f]{64}$'),
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  accuracy_meters DOUBLE PRECISION NOT NULL,
  distance_meters DOUBLE PRECISION,
  reason TEXT NOT NULL DEFAULT 'PROCESSING',
  order_id UUID REFERENCES public.orders(id) ON DELETE SET NULL,
  attempted_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

CREATE INDEX order_attempt_logs_rate_limit_idx
  ON public.order_attempt_logs (ip_hash, table_id, attempted_at DESC);
CREATE INDEX order_attempt_logs_audit_idx
  ON public.order_attempt_logs (attempted_at DESC, reason);

ALTER TABLE public.order_attempt_logs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.order_attempt_logs FROM PUBLIC, anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE
  ON public.order_attempt_logs TO service_role;

COMMENT ON TABLE public.order_attempt_logs IS
  'Audit log for customer QR checkout attempts. ip_hash is an HMAC, not a raw IP.';

CREATE OR REPLACE FUNCTION public.create_store_settings_for_outlet()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
BEGIN
  INSERT INTO public.store_settings (outlet_id)
  VALUES (NEW.id)
  ON CONFLICT (outlet_id) DO NOTHING;
  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.create_store_settings_for_outlet()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_create_store_settings_for_outlet ON public.outlets;
CREATE TRIGGER trg_create_store_settings_for_outlet
  AFTER INSERT ON public.outlets
  FOR EACH ROW
  EXECUTE FUNCTION public.create_store_settings_for_outlet();

INSERT INTO public.store_settings (outlet_id)
SELECT id FROM public.outlets
ON CONFLICT (outlet_id) DO NOTHING;

-- Serialize requests for a particular IP/table pair so concurrent requests
-- cannot all pass the 5-per-minute limit.
CREATE OR REPLACE FUNCTION public.begin_qr_order_attempt(
  p_attempt_id UUID,
  p_outlet_id UUID,
  p_table_id UUID,
  p_table_number TEXT,
  p_ip_hash TEXT,
  p_latitude DOUBLE PRECISION,
  p_longitude DOUBLE PRECISION,
  p_accuracy_meters DOUBLE PRECISION
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_recent_attempts INTEGER;
BEGIN
  IF p_attempt_id IS NULL
     OR p_outlet_id IS NULL
     OR p_table_id IS NULL
     OR p_ip_hash !~ '^[0-9a-f]{64}$'
     OR p_latitude NOT BETWEEN -90 AND 90
     OR p_longitude NOT BETWEEN -180 AND 180
     OR p_accuracy_meters < 0 THEN
    RAISE EXCEPTION 'Data percobaan pesanan tidak valid'
      USING ERRCODE = '22023';
  END IF;

  PERFORM pg_advisory_xact_lock(
    hashtextextended(p_ip_hash || ':' || p_table_id::TEXT, 0)
  );

  SELECT COUNT(*)::INTEGER
    INTO v_recent_attempts
  FROM public.order_attempt_logs
  WHERE ip_hash = p_ip_hash
    AND table_id = p_table_id
    AND attempted_at > NOW() - INTERVAL '1 minute';

  IF v_recent_attempts >= 5 THEN
    INSERT INTO public.order_attempt_logs (
      attempt_id, outlet_id, table_id, table_number, ip_hash,
      latitude, longitude, accuracy_meters, reason
    ) VALUES (
      p_attempt_id, p_outlet_id, p_table_id, left(p_table_number, 40), p_ip_hash,
      p_latitude, p_longitude, p_accuracy_meters, 'RATE_LIMITED'
    );
    RETURN FALSE;
  END IF;

  INSERT INTO public.order_attempt_logs (
    attempt_id, outlet_id, table_id, table_number, ip_hash,
    latitude, longitude, accuracy_meters
  ) VALUES (
    p_attempt_id, p_outlet_id, p_table_id, left(p_table_number, 40), p_ip_hash,
    p_latitude, p_longitude, p_accuracy_meters
  );
  RETURN TRUE;
END;
$$;

REVOKE ALL ON FUNCTION public.begin_qr_order_attempt(
  UUID, UUID, UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.begin_qr_order_attempt(
  UUID, UUID, UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION
) TO service_role;

COMMENT ON FUNCTION public.begin_qr_order_attempt(
  UUID, UUID, UUID, TEXT, TEXT, DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION
) IS 'Atomically records and rate-limits QR order attempts to five per IP/table per minute.';

-- The public checkout RPC is now callable only by the Edge Function's
-- service-role client. Its internal pricing, promo, QR-token, and idempotency
-- checks remain the authoritative implementation.
CREATE OR REPLACE FUNCTION public.submit_qr_order(
  p_outlet_id UUID,
  p_table_id UUID,
  p_items JSONB,
  p_table_token TEXT,
  p_customer_name TEXT,
  p_notes TEXT,
  p_promo_code TEXT,
  p_member_phone TEXT,
  p_request_id UUID,
  p_product_promo_id UUID
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  PERFORM set_config('app.order_metadata_mutation', 'on', TRUE);
  PERFORM set_config('app.order_financial_mutation', 'on', TRUE);
  PERFORM set_config('app.qr_order_force_pending', 'on', TRUE);

  RETURN public.create_self_order(
    p_outlet_id,
    p_table_id,
    p_items,
    p_table_token,
    p_customer_name,
    p_notes,
    p_promo_code,
    p_member_phone,
    p_request_id,
    p_product_promo_id
  );
EXCEPTION WHEN OTHERS THEN
  RAISE LOG 'submit_qr_order failed sqlstate=% message=%', SQLSTATE, SQLERRM;
  RAISE;
END;
$$;

REVOKE ALL ON FUNCTION public.submit_qr_order(
  UUID, UUID, JSONB, TEXT, TEXT, TEXT, TEXT, TEXT, UUID, UUID
) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.submit_qr_order(
  UUID, UUID, JSONB, TEXT, TEXT, TEXT, TEXT, TEXT, UUID, UUID
) TO service_role;

DO $$
DECLARE
  v_function RECORD;
BEGIN
  FOR v_function IN
    SELECT p.oid::REGPROCEDURE AS signature
    FROM pg_catalog.pg_proc p
    JOIN pg_catalog.pg_namespace n ON n.oid = p.pronamespace
    WHERE n.nspname = 'public'
      AND p.proname = 'create_self_order'
  LOOP
    EXECUTE format(
      'REVOKE ALL ON FUNCTION %s FROM PUBLIC, anon, authenticated',
      v_function.signature
    );
  END LOOP;
END;
$$;

-- Defense in depth: no direct REST inserts, even if a permissive policy is
-- accidentally restored in a later migration.
REVOKE INSERT ON public.orders FROM PUBLIC, anon, authenticated;
REVOKE INSERT ON public.order_items FROM PUBLIC, anon, authenticated;
REVOKE INSERT ON public.order_item_options FROM PUBLIC, anon, authenticated;

DROP POLICY IF EXISTS orders_insert ON public.orders;
DROP POLICY IF EXISTS orders_insert_anon ON public.orders;
DROP POLICY IF EXISTS order_items_insert ON public.order_items;
DROP POLICY IF EXISTS order_items_insert_anon ON public.order_items;
DROP POLICY IF EXISTS oio_insert_anon ON public.order_item_options;
DROP POLICY IF EXISTS oio_insert_auth ON public.order_item_options;

-- Do not auto-confirm an order created through the customer QR checkout.
-- It must remain draft until a cashier explicitly accepts it.
CREATE OR REPLACE FUNCTION public.enforce_self_order_enabled()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_settings JSONB;
  v_now TIME;
  v_open TIME;
  v_close TIME;
  v_enabled BOOLEAN;
  v_schedule BOOLEAN;
  v_require_name BOOLEAN;
  v_allow_notes BOOLEAN;
  v_auto_confirm BOOLEAN;
BEGIN
  IF NEW.order_type <> 'self_order' THEN
    RETURN NEW;
  END IF;

  SELECT COALESCE(settings, '{}'::JSONB)
    INTO v_settings
  FROM public.outlets
  WHERE id = NEW.outlet_id;

  v_enabled := COALESCE((v_settings->>'self_order_enabled')::BOOLEAN, TRUE);
  IF NOT v_enabled THEN
    RAISE EXCEPTION 'Pesanan online sedang ditutup'
      USING ERRCODE = '55000';
  END IF;

  v_schedule := COALESCE(
    (v_settings->>'self_order_schedule_enabled')::BOOLEAN,
    FALSE
  );
  IF v_schedule THEN
    v_now := (NOW() AT TIME ZONE 'Asia/Jakarta')::TIME;
    v_open := CASE
      WHEN (v_settings->>'self_order_open_time') ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
        THEN (v_settings->>'self_order_open_time')::TIME
      ELSE TIME '10:00'
    END;
    v_close := CASE
      WHEN (v_settings->>'self_order_close_time') ~ '^([01][0-9]|2[0-3]):[0-5][0-9]$'
        THEN (v_settings->>'self_order_close_time')::TIME
      ELSE TIME '22:00'
    END;

    IF v_open <> v_close AND NOT (
      CASE
        WHEN v_open < v_close THEN v_now >= v_open AND v_now < v_close
        ELSE v_now >= v_open OR v_now < v_close
      END
    ) THEN
      RAISE EXCEPTION '%', COALESCE(
        NULLIF(v_settings->>'self_order_closed_message', ''),
        'Order online sedang tutup. Silakan datang langsung.'
      ) USING ERRCODE = '55000';
    END IF;
  END IF;

  v_require_name := COALESCE(
    (v_settings->>'self_order_require_name')::BOOLEAN,
    FALSE
  );
  IF v_require_name AND NULLIF(BTRIM(NEW.customer_name), '') IS NULL THEN
    RAISE EXCEPTION 'Nama pelanggan wajib diisi untuk order online'
      USING ERRCODE = '22023';
  END IF;

  v_allow_notes := COALESCE(
    (v_settings->>'self_order_allow_notes')::BOOLEAN,
    TRUE
  );
  IF NOT v_allow_notes THEN
    NEW.notes := NULL;
  END IF;

  v_auto_confirm := COALESCE(
    (v_settings->>'self_order_auto_confirm')::BOOLEAN,
    FALSE
  );
  IF v_auto_confirm
     AND current_setting('app.qr_order_force_pending', TRUE) IS DISTINCT FROM 'on' THEN
    NEW.status := 'confirmed';
  END IF;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.enforce_self_order_enabled()
  FROM PUBLIC, anon, authenticated;
