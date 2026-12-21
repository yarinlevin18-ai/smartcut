-- Carmelis Studio: real admin authorization
-- Created: 2026-12-21
--
-- Before this migration every write/admin policy used
-- auth.role() = 'authenticated', so ANY signed-in Supabase user (for example
-- someone who self-registered through the public Auth API) had full admin
-- access to bookings, customers' phone numbers, OAuth tokens, etc.
--
-- This migration:
--   1. Adds public.admins (allow-list of admin user ids).
--   2. Adds public.is_admin() (SECURITY DEFINER) used by policies and the app.
--   3. Rewrites every "any authenticated user" policy to use is_admin().
--      Public SELECT policies are unchanged.
--   4. Drops bookings_anon_insert: bookings are only created by the
--      createBooking server action through the service role, and the policy
--      let anyone insert rows with any status (e.g. status='confirmed').
--   5. Pins search_path on get_available_slots / set_updated_at.
--
-- AFTER RUNNING: add the owner's auth user id to public.admins, e.g.
--   INSERT INTO public.admins (user_id) VALUES ('00000000-0000-0000-0000-000000000000');
-- (find the id in Supabase dashboard → Authentication → Users), or run
--   ADMIN_EMAIL=... ADMIN_PASSWORD=... node scripts/create-admin.mjs
-- Until a row exists, nobody can use the admin panel.

-- ============================================================================
-- 1. admins table — no client policies; only the service role / SQL editor
--    can read or change it.
-- ============================================================================
CREATE TABLE IF NOT EXISTS public.admins (
  user_id    UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.admins ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.admins FROM anon, authenticated;

COMMENT ON TABLE public.admins IS
  'Allow-list of admin users. RLS on with no policies: managed via service role / SQL editor only.';

-- ============================================================================
-- 2. is_admin()
-- ============================================================================
CREATE OR REPLACE FUNCTION public.is_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $func$
  SELECT EXISTS (
    SELECT 1 FROM public.admins WHERE user_id = auth.uid()
  );
$func$;

REVOKE ALL ON FUNCTION public.is_admin() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.is_admin() TO anon, authenticated, service_role;

-- ============================================================================
-- 3. Rewrite admin policies
-- ============================================================================

-- site_content (public SELECT kept)
DROP POLICY IF EXISTS "site_content_authenticated_update" ON site_content;
CREATE POLICY "site_content_admin_update" ON site_content
  FOR UPDATE USING (public.is_admin()) WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "site_content_authenticated_delete" ON site_content;
CREATE POLICY "site_content_admin_delete" ON site_content
  FOR DELETE USING (public.is_admin());

-- services (public SELECT kept)
DROP POLICY IF EXISTS "services_authenticated_insert" ON services;
CREATE POLICY "services_admin_insert" ON services
  FOR INSERT WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "services_authenticated_update" ON services;
CREATE POLICY "services_admin_update" ON services
  FOR UPDATE USING (public.is_admin()) WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "services_authenticated_delete" ON services;
CREATE POLICY "services_admin_delete" ON services
  FOR DELETE USING (public.is_admin());

-- gallery (public SELECT kept)
DROP POLICY IF EXISTS "gallery_authenticated_insert" ON gallery;
CREATE POLICY "gallery_admin_insert" ON gallery
  FOR INSERT WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "gallery_authenticated_update" ON gallery;
CREATE POLICY "gallery_admin_update" ON gallery
  FOR UPDATE USING (public.is_admin()) WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "gallery_authenticated_delete" ON gallery;
CREATE POLICY "gallery_admin_delete" ON gallery
  FOR DELETE USING (public.is_admin());

-- bookings
DROP POLICY IF EXISTS "bookings_anon_insert" ON bookings;
DROP POLICY IF EXISTS "bookings_authenticated_select" ON bookings;
CREATE POLICY "bookings_admin_select" ON bookings
  FOR SELECT USING (public.is_admin());
DROP POLICY IF EXISTS "bookings_authenticated_update" ON bookings;
CREATE POLICY "bookings_admin_update" ON bookings
  FOR UPDATE USING (public.is_admin()) WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "bookings_authenticated_delete" ON bookings;
CREATE POLICY "bookings_admin_delete" ON bookings
  FOR DELETE USING (public.is_admin());

-- availability_config (public SELECT kept)
DROP POLICY IF EXISTS "availability_config_authenticated_insert" ON availability_config;
CREATE POLICY "availability_config_admin_insert" ON availability_config
  FOR INSERT WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "availability_config_authenticated_update" ON availability_config;
CREATE POLICY "availability_config_admin_update" ON availability_config
  FOR UPDATE USING (public.is_admin()) WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "availability_config_authenticated_delete" ON availability_config;
CREATE POLICY "availability_config_admin_delete" ON availability_config
  FOR DELETE USING (public.is_admin());

-- blocked_dates (public SELECT kept)
DROP POLICY IF EXISTS "blocked_dates_authenticated_insert" ON blocked_dates;
CREATE POLICY "blocked_dates_admin_insert" ON blocked_dates
  FOR INSERT WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "blocked_dates_authenticated_update" ON blocked_dates;
CREATE POLICY "blocked_dates_admin_update" ON blocked_dates
  FOR UPDATE USING (public.is_admin()) WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "blocked_dates_authenticated_delete" ON blocked_dates;
CREATE POLICY "blocked_dates_admin_delete" ON blocked_dates
  FOR DELETE USING (public.is_admin());

-- notifications
DROP POLICY IF EXISTS "notifications_authenticated_select" ON notifications;
CREATE POLICY "notifications_admin_select" ON notifications
  FOR SELECT USING (public.is_admin());
DROP POLICY IF EXISTS "notifications_authenticated_update" ON notifications;
CREATE POLICY "notifications_admin_update" ON notifications
  FOR UPDATE USING (public.is_admin()) WITH CHECK (public.is_admin());

-- products (public may read active rows; admins read all)
DROP POLICY IF EXISTS "products_anon_select_active" ON products;
CREATE POLICY "products_anon_select_active" ON products
  FOR SELECT USING (is_active = true OR public.is_admin());
DROP POLICY IF EXISTS "products_authenticated_insert" ON products;
CREATE POLICY "products_admin_insert" ON products
  FOR INSERT WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "products_authenticated_update" ON products;
CREATE POLICY "products_admin_update" ON products
  FOR UPDATE USING (public.is_admin()) WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "products_authenticated_delete" ON products;
CREATE POLICY "products_admin_delete" ON products
  FOR DELETE USING (public.is_admin());

-- storage: products bucket (public read kept)
DROP POLICY IF EXISTS "Authenticated write products bucket" ON storage.objects;
CREATE POLICY "Admin write products bucket" ON storage.objects
  FOR INSERT WITH CHECK (bucket_id = 'products' AND public.is_admin());
DROP POLICY IF EXISTS "Authenticated update products bucket" ON storage.objects;
CREATE POLICY "Admin update products bucket" ON storage.objects
  FOR UPDATE
  USING (bucket_id = 'products' AND public.is_admin())
  WITH CHECK (bucket_id = 'products' AND public.is_admin());
DROP POLICY IF EXISTS "Authenticated delete products bucket" ON storage.objects;
CREATE POLICY "Admin delete products bucket" ON storage.objects
  FOR DELETE USING (bucket_id = 'products' AND public.is_admin());

-- storage: gallery bucket. Its write policies were created by hand in the
-- dashboard (see 002_storage.sql), so their names are unknown here. Add
-- admin-only policies; the owner must delete the old "authenticated" ones in
-- Storage → Policies, because permissive policies are OR-ed together.
DROP POLICY IF EXISTS "Admin write gallery bucket" ON storage.objects;
CREATE POLICY "Admin write gallery bucket" ON storage.objects
  FOR INSERT WITH CHECK (bucket_id = 'gallery' AND public.is_admin());
DROP POLICY IF EXISTS "Admin update gallery bucket" ON storage.objects;
CREATE POLICY "Admin update gallery bucket" ON storage.objects
  FOR UPDATE
  USING (bucket_id = 'gallery' AND public.is_admin())
  WITH CHECK (bucket_id = 'gallery' AND public.is_admin());
DROP POLICY IF EXISTS "Admin delete gallery bucket" ON storage.objects;
CREATE POLICY "Admin delete gallery bucket" ON storage.objects
  FOR DELETE USING (bucket_id = 'gallery' AND public.is_admin());

-- oauth_tokens (credentials — admins only)
DROP POLICY IF EXISTS "oauth_tokens_authenticated_select" ON oauth_tokens;
CREATE POLICY "oauth_tokens_admin_select" ON oauth_tokens
  FOR SELECT USING (public.is_admin());
DROP POLICY IF EXISTS "oauth_tokens_authenticated_insert" ON oauth_tokens;
CREATE POLICY "oauth_tokens_admin_insert" ON oauth_tokens
  FOR INSERT WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "oauth_tokens_authenticated_update" ON oauth_tokens;
CREATE POLICY "oauth_tokens_admin_update" ON oauth_tokens
  FOR UPDATE USING (public.is_admin()) WITH CHECK (public.is_admin());
DROP POLICY IF EXISTS "oauth_tokens_authenticated_delete" ON oauth_tokens;
CREATE POLICY "oauth_tokens_admin_delete" ON oauth_tokens
  FOR DELETE USING (public.is_admin());

-- ============================================================================
-- 4. Pin search_path on functions (body of get_available_slots copied
--    unchanged from 003_scheduling.sql; only SET search_path differs).
-- ============================================================================
CREATE OR REPLACE FUNCTION get_available_slots(p_service_id uuid, p_date date)
RETURNS TABLE (slot_start timestamptz)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $func$
DECLARE
  v_duration_min  integer;
  v_weekday       smallint;
  v_cfg           availability_config%ROWTYPE;
  v_tz            constant text := 'Asia/Jerusalem';
  v_cursor        time;
  v_step          constant interval := interval '15 minutes';
  v_slot_start_tz timestamptz;
  v_slot_end_tz   timestamptz;
  v_last_start    time;
BEGIN
  -- 1. Service duration
  SELECT duration_minutes INTO v_duration_min FROM services WHERE id = p_service_id;
  IF v_duration_min IS NULL THEN
    RETURN;
  END IF;

  -- 2. Weekday (0=Sun, matches JS getDay)
  v_weekday := EXTRACT(DOW FROM p_date)::smallint;

  -- 3. Blocked date short-circuit
  IF EXISTS (SELECT 1 FROM blocked_dates WHERE date = p_date) THEN
    RETURN;
  END IF;

  -- 4. Weekly config (single-barber: barber_id IS NULL)
  SELECT * INTO v_cfg
  FROM availability_config
  WHERE weekday = v_weekday AND barber_id IS NULL
  LIMIT 1;

  IF NOT FOUND OR v_cfg.is_closed THEN
    RETURN;
  END IF;

  -- Last legal start time so the slot fits before close.
  v_last_start := v_cfg.close_time - make_interval(mins => v_duration_min);
  v_cursor := v_cfg.open_time;

  WHILE v_cursor <= v_last_start LOOP
    -- Skip slots whose [start, start+duration) overlaps the break window.
    IF v_cfg.break_start IS NOT NULL
       AND v_cursor < v_cfg.break_end
       AND (v_cursor + make_interval(mins => v_duration_min)) > v_cfg.break_start
    THEN
      v_cursor := v_cursor + v_step;
      CONTINUE;
    END IF;

    -- Local wall-clock -> timestamptz in Asia/Jerusalem.
    v_slot_start_tz := (p_date + v_cursor) AT TIME ZONE v_tz;
    v_slot_end_tz   := v_slot_start_tz + make_interval(mins => v_duration_min);

    -- Past slots are not bookable.
    IF v_slot_start_tz <= now() THEN
      v_cursor := v_cursor + v_step;
      CONTINUE;
    END IF;

    -- Skip if any non-cancelled booking on the same barber lane overlaps.
    IF NOT EXISTS (
      SELECT 1 FROM bookings b
      WHERE b.status <> 'cancelled'
        AND b.slot_start IS NOT NULL
        AND b.slot_end IS NOT NULL
        AND b.barber_id IS NOT DISTINCT FROM NULL  -- single-barber lane
        AND tstzrange(b.slot_start, b.slot_end, '[)') && tstzrange(v_slot_start_tz, v_slot_end_tz, '[)')
    ) THEN
      slot_start := v_slot_start_tz;
      RETURN NEXT;
    END IF;

    v_cursor := v_cursor + v_step;
  END LOOP;

  RETURN;
END;
$func$;

GRANT EXECUTE ON FUNCTION get_available_slots(uuid, date) TO anon, authenticated;

ALTER FUNCTION set_updated_at() SET search_path = public, pg_temp;
