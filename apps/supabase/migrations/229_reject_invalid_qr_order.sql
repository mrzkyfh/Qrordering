-- Reject an invalid incoming QR order before it reaches the kitchen.
-- The reason and actor are recorded; paid or already-processed orders cannot
-- use this lightweight rejection flow.

CREATE OR REPLACE FUNCTION public.reject_invalid_qr_order(
  p_order_id UUID,
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order public.orders%ROWTYPE;
  v_actor public.profiles%ROWTYPE;
  v_reason TEXT := btrim(COALESCE(p_reason, ''));
BEGIN
  SELECT * INTO v_actor
  FROM public.profiles
  WHERE id = auth.uid() AND is_active;

  IF v_actor.id IS NULL
     OR v_actor.role::TEXT NOT IN ('owner', 'admin', 'manajer', 'kasir') THEN
    RAISE EXCEPTION 'Tidak berwenang menolak pesanan QR'
      USING ERRCODE = '42501';
  END IF;
  IF length(v_reason) < 3 OR length(v_reason) > 300 THEN
    RAISE EXCEPTION 'Alasan penolakan wajib diisi (3-300 karakter)'
      USING ERRCODE = '22023';
  END IF;

  SELECT * INTO v_order
  FROM public.orders
  WHERE id = p_order_id
  FOR UPDATE;

  IF v_order.id IS NULL
     OR NOT (v_actor.role::TEXT = 'owner' OR v_actor.outlet_id = v_order.outlet_id) THEN
    RAISE EXCEPTION 'Pesanan tidak ditemukan atau berasal dari outlet lain'
      USING ERRCODE = '42501';
  END IF;
  IF v_order.order_type <> 'self_order' OR v_order.status <> 'draft' THEN
    RAISE EXCEPTION 'Hanya pesanan QR yang belum dikonfirmasi yang dapat ditolak'
      USING ERRCODE = '22023';
  END IF;
  IF EXISTS (SELECT 1 FROM public.payments p WHERE p.order_id = v_order.id) THEN
    RAISE EXCEPTION 'Pesanan yang sudah memiliki pembayaran tidak dapat ditolak dari antrean'
      USING ERRCODE = '22023';
  END IF;

  UPDATE public.payment_claims
  SET status = 'CANCELLED',
      rejection_reason = v_reason,
      reviewed_by = v_actor.id,
      reviewed_at = now(),
      updated_at = now()
  WHERE order_id = v_order.id
    AND status IN ('PENDING', 'WAITING_VERIFICATION', 'VERIFICATION_FAILED');

  PERFORM set_config('app.order_status_mutation', 'on', true);
  UPDATE public.orders
  SET status = 'cancelled',
      cancel_reason = v_reason,
      updated_at = now()
  WHERE id = v_order.id;

  INSERT INTO public.order_audit_log(
    order_id, outlet_id, actor_id, actor_name, action,
    old_value, new_value, notes
  ) VALUES (
    v_order.id, v_order.outlet_id, v_actor.id, v_actor.full_name,
    'reject_qr_order',
    jsonb_build_object('status', v_order.status),
    jsonb_build_object('status', 'cancelled', 'reason', v_reason),
    v_reason
  );

  RETURN jsonb_build_object(
    'id', v_order.id,
    'status', 'cancelled',
    'reason', v_reason
  );
END;
$$;

REVOKE ALL ON FUNCTION public.reject_invalid_qr_order(UUID, TEXT)
  FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.reject_invalid_qr_order(UUID, TEXT)
  TO authenticated;

COMMENT ON FUNCTION public.reject_invalid_qr_order(UUID, TEXT) IS
  'Rejects an unpaid draft self-order with a mandatory audited reason.';
