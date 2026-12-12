-- Hand-entered species sent for review (Serge, 2026-12-12).
--
-- A species the diver can't find in the app's species list can be added by
-- hand with "Submit species for public record". The sighting stays in the
-- dive's payload (payload.species[], submitForReview = true); this view
-- lists every such sighting so the team can check the name before it is
-- listed as a public sighting. Nothing new is stored.
--
-- To review (SQL editor, as the project owner):
--   select * from public.species_submission_queue;
-- Listing approved names as public sightings comes later. See docs/species.md.

create view public.species_submission_queue
with (security_invoker = true) as
select
  d.id as dive_id,
  (s.value ->> 'id')::uuid as sighting_id,
  s.value ->> 'name' as name,
  nullif(s.value ->> 'count', '')::integer as count,
  nullif(s.value ->> 'note', '') as note,
  d.start_time,
  d.site_name,
  d.country_code,
  extensions.st_y(d.location::extensions.geometry) as latitude,
  extensions.st_x(d.location::extensions.geometry) as longitude,
  d.user_id,
  d.updated_at
from public.dives d
cross join lateral jsonb_array_elements(coalesce(d.payload -> 'species', '[]'::jsonb)) as s(value)
where not d.deleted
  and (s.value ->> 'submitForReview')::boolean is true
  and s.value ->> 'speciesID' is null
order by d.updated_at;

revoke all on public.species_submission_queue from anon, authenticated;
