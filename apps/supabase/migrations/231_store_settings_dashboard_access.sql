-- Allow the authenticated owner panel to read and update geofence settings.
-- Public customers and staff below manager rank retain no write access.
GRANT SELECT, UPDATE ON public.store_settings TO authenticated;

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
