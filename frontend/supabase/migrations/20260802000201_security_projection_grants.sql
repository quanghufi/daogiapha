-- Correct inherited ACLs on privacy projection views.
-- The legacy database had broad default grants; these views are read-only.

BEGIN;

REVOKE ALL ON TABLE public.people_visible, public.profiles_visible,
  public.families_visible, public.children_visible
  FROM anon, authenticated;
REVOKE ALL ON TABLE public.people_visible, public.profiles_visible,
  public.families_visible, public.children_visible
  FROM PUBLIC;

GRANT SELECT ON TABLE public.people_visible, public.profiles_visible,
  public.families_visible, public.children_visible
  TO anon, authenticated;

COMMIT;
