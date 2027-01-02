-- Fixes `submission_alert_targets`: the Vault's view has a `secret` column
-- too, so the parameter has to say which one it means (error 42702).

create or replace function public.submission_alert_targets(site uuid, secret text)
returns table (site_name text, token text, environment text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from vault.decrypted_secrets v
                 where v.name = 'submission_alert_secret' and v.decrypted_secret = submission_alert_targets.secret) then
    raise exception 'Wrong alert secret' using errcode = '42501';
  end if;
  return query
    select s.name, d.token, d.environment
    from public.diver_sites s
    cross join public.review_devices d
    where s.id = site and s.submission_status = 'pending' and not s.deleted;
end;
$$;

revoke all on function public.submission_alert_targets(uuid, text) from public, anon, authenticated;
grant execute on function public.submission_alert_targets(uuid, text) to service_role;
