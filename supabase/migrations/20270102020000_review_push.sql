-- Phone notifications to reviewers when a dive site is submitted.
--
-- A submission calls the Edge Function `submission-alert` with the site's
-- id. The function asks `submission_alert_targets` whom to tell and sends
-- through Apple. Nothing here can stop a diver's save: with no setup, or on
-- any error, the submission goes in and no notification is sent.
--
-- Setup (docs/supabase-setup.md): two Vault secrets, `submission_alert_url`
-- and `submission_alert_secret`.

create extension if not exists pg_net;

create table public.review_devices (
  token       text primary key check (token ~ '^[0-9a-f]+$' and length(token) between 8 and 400),
  user_id     uuid not null references public.reviewers (user_id) on delete cascade,
  environment text not null check (environment in ('sandbox', 'production')),
  updated_at  timestamptz not null default now()
);
create index review_devices_user_idx on public.review_devices (user_id);
alter table public.review_devices enable row level security;
-- No policies and no grants: only the functions below touch it.
revoke all on public.review_devices from anon, authenticated;

-- A phone belongs to whichever reviewer signed in on it last.
create or replace function public.register_review_device(device_token text, apns_environment text)
returns void
language plpgsql
security definer
set search_path = ''
as $$
begin
  perform public.require_reviewer();
  insert into public.review_devices as d (token, user_id, environment)
  values (device_token, (select auth.uid()), apns_environment)
  on conflict (token) do update set
    user_id = excluded.user_id, environment = excluded.environment, updated_at = now();
end;
$$;

create or replace function public.unregister_review_device(device_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.review_devices where token = device_token and user_id = (select auth.uid());
$$;

-- For the Edge Function only: a site still waiting, and each phone to tell.
create or replace function public.submission_alert_targets(site uuid)
returns table (site_name text, token text, environment text)
language sql
stable
security definer
set search_path = ''
as $$
  select s.name, d.token, d.environment
  from public.diver_sites s
  cross join public.review_devices d
  where s.id = site and s.submission_status = 'pending' and not s.deleted;
$$;

-- For the Edge Function only: Apple says the app is gone from this phone.
create or replace function public.forget_review_device(device_token text)
returns void
language sql
security definer
set search_path = ''
as $$
  delete from public.review_devices where token = device_token;
$$;

-- New submissions and ones sent again alert; editing a waiting one doesn't.
create or replace function public.diver_sites_alert()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  target text;
  secret text;
begin
  if new.deleted or new.submission_status is distinct from 'pending' then return null; end if;
  if tg_op = 'UPDATE' and not old.deleted and old.submission_status = 'pending'
     and old.submitted_at is not distinct from new.submitted_at then return null; end if;
  select decrypted_secret into target from vault.decrypted_secrets where name = 'submission_alert_url';
  select decrypted_secret into secret from vault.decrypted_secrets where name = 'submission_alert_secret';
  if target is null or secret is null then return null; end if;
  perform net.http_post(
    url := target,
    body := jsonb_build_object('site', new.id),
    headers := jsonb_build_object('Content-Type', 'application/json', 'x-alert-secret', secret));
  return null;
exception when others then
  raise warning 'submission alert not sent: %', sqlerrm;
  return null;
end;
$$;

create trigger d_alert after insert or update on public.diver_sites
  for each row execute function public.diver_sites_alert();

revoke all on function public.register_review_device(text, text) from public, anon, authenticated;
revoke all on function public.unregister_review_device(text) from public, anon, authenticated;
revoke all on function public.submission_alert_targets(uuid) from public, anon, authenticated;
revoke all on function public.forget_review_device(text) from public, anon, authenticated;
revoke all on function public.diver_sites_alert() from public, anon, authenticated;
grant execute on function public.register_review_device(text, text) to authenticated;
grant execute on function public.unregister_review_device(text) to authenticated;
grant execute on function public.submission_alert_targets(uuid) to service_role;
grant execute on function public.forget_review_device(text) to service_role;
