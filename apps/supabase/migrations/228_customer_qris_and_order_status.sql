-- Customer QRIS screen and capability-scoped order status.
-- Only public payment presentation fields are returned by table token; customer
-- order status still requires the per-order customer_access_token.

CREATE OR REPLACE FUNCTION public.get_public_payment_config(p_token TEXT)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public
AS $$
  SELECT CASE WHEN o.id IS NULL THEN NULL ELSE jsonb_build_object(
    'qris_image_url', NULLIF(o.settings->>'qris_image_url', ''),
    'qris_merchant_name', NULLIF(o.settings->>'qris_merchant_name', ''),
    'payment_timeout_minutes', GREATEST(1, LEAST(120,
      COALESCE((o.settings->>'payment_timeout_minutes')::INTEGER, 15))),
    'kitchen_after_payment', COALESCE((o.settings->>'kitchen_after_payment')::BOOLEAN, true)
  ) END
  FROM public.restaurant_tables t
  JOIN public.outlets o ON o.id = t.outlet_id AND o.is_active
  WHERE t.qr_token = p_token
    AND t.is_active
  LIMIT 1
$$;

REVOKE ALL ON FUNCTION public.get_public_payment_config(TEXT) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_public_payment_config(TEXT) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.change_self_order_to_cashier(
  p_order_id UUID,
  p_access_token UUID
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  UPDATE public.orders o
  SET notes = replace(
        COALESCE(o.notes, ''),
        'Cara bayar: QRIS (menunggu verifikasi petugas)',
        'Cara bayar: Bayar di kasir'
      ),
      updated_at = now()
  WHERE o.id = p_order_id
    AND o.customer_access_token = p_access_token
    AND o.order_type = 'self_order'
    AND o.status IN ('draft', 'confirmed')
    AND NOT EXISTS (
      SELECT 1 FROM public.payments p WHERE p.order_id = o.id
    );

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Pesanan tidak dapat diganti ke pembayaran di kasir'
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.payment_claims
  SET status = 'CANCELLED',
      rejection_reason = 'Pelanggan mengganti pembayaran ke kasir',
      updated_at = now()
  WHERE order_id = p_order_id
    AND status IN ('PENDING', 'WAITING_VERIFICATION');

  RETURN true;
END;
$$;

REVOKE ALL ON FUNCTION public.change_self_order_to_cashier(UUID, UUID) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.change_self_order_to_cashier(UUID, UUID) TO anon, authenticated;

CREATE OR REPLACE FUNCTION public.get_self_orders(p_orders JSONB)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF p_orders IS NULL OR jsonb_typeof(p_orders) <> 'array' THEN
    RAISE EXCEPTION 'Daftar order tidak valid' USING ERRCODE = '22023';
  END IF;
  IF jsonb_array_length(p_orders) > 50 THEN
    RAISE EXCEPTION 'Maksimal 50 order per permintaan histori' USING ERRCODE = '22023';
  END IF;
  IF EXISTS (
    SELECT 1 FROM jsonb_array_elements(p_orders) AS entry(value)
    WHERE jsonb_typeof(entry.value) <> 'object'
      OR COALESCE(entry.value->>'id', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
      OR COALESCE(entry.value->>'access_token', '') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
  ) THEN
    RAISE EXCEPTION 'Identitas order tidak valid' USING ERRCODE = '22023';
  END IF;

  RETURN (
    WITH requested AS (
      SELECT (entry.value->>'id')::UUID AS id,
             (entry.value->>'access_token')::UUID AS access_token
      FROM jsonb_array_elements(p_orders) AS entry(value)
    )
    SELECT COALESCE(jsonb_agg(row ORDER BY row->>'created_at' DESC), '[]'::JSONB)
    FROM (
      SELECT jsonb_build_object(
        'id', o.id,
        'order_number', o.order_number,
        'status', o.status,
        'total_amount', o.total_amount,
        'created_at', o.created_at,
        'is_paid', COALESCE((SELECT SUM(p.amount) FROM public.payments p WHERE p.order_id = o.id), 0) >= o.total_amount,
        'payment_status', claim.status,
        'payment_expires_at', claim.expires_at,
        'payment_rejection_reason', claim.rejection_reason,
        'items', COALESCE((
          SELECT jsonb_agg(jsonb_build_object(
            'name', mi.name,
            'quantity', oi.quantity,
            'total', oi.subtotal
          ) ORDER BY oi.id)
          FROM public.order_items oi
          JOIN public.menu_items mi ON mi.id = oi.menu_item_id
          WHERE oi.order_id = o.id
        ), '[]'::JSONB)
      ) AS row
      FROM requested r
      JOIN public.orders o
        ON o.id = r.id
       AND o.customer_access_token = r.access_token
      LEFT JOIN LATERAL (
        SELECT pc.status, pc.expires_at, pc.rejection_reason
        FROM public.payment_claims pc
        WHERE pc.order_id = o.id
        ORDER BY pc.created_at DESC
        LIMIT 1
      ) claim ON true
      WHERE o.order_type = 'self_order'
    ) rows
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_self_orders(JSONB) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_self_orders(JSONB) TO anon, authenticated;

COMMENT ON FUNCTION public.get_public_payment_config(TEXT) IS
  'Public QRIS presentation settings resolved only through an active table token.';
COMMENT ON FUNCTION public.get_self_orders(JSONB) IS
  'Customer order, payment claim, and kitchen status protected by customer_access_token.';

-- Payment and kitchen are separate axes in the product design. The legacy QRIS
-- reviewer finalizes the payment (temporarily setting orders.status = paid).
-- Once the claim is paid, return the operational order to confirmed so it can
-- enter the kitchen queue while payments remains the source of truth for paid.
CREATE OR REPLACE FUNCTION public.route_verified_qris_to_kitchen()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_after_payment BOOLEAN;
BEGIN
  IF NEW.status = 'PAID' AND OLD.status IS DISTINCT FROM NEW.status THEN
    SELECT COALESCE((o.settings->>'kitchen_after_payment')::BOOLEAN, true)
      INTO v_after_payment
    FROM public.outlets o
    WHERE o.id = NEW.outlet_id;

    IF v_after_payment THEN
      PERFORM set_config('app.order_status_mutation', 'on', true);
      UPDATE public.orders
      SET status = 'confirmed', updated_at = now()
      WHERE id = NEW.order_id
        AND status = 'paid';
    END IF;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_route_verified_qris_to_kitchen ON public.payment_claims;
CREATE TRIGGER trg_route_verified_qris_to_kitchen
AFTER UPDATE OF status ON public.payment_claims
FOR EACH ROW
EXECUTE FUNCTION public.route_verified_qris_to_kitchen();
