-- The alert's shared secret stays in the Vault: the Edge Function hands back
-- what it was called with, and the database checks it. Nobody has to copy
-- the secret anywhere.

drop function public.submission_alert_targets(uuid);

create function public.submission_alert_targets(site uuid, secret text)
returns table (site_name text, token text, environment text)
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not exists (select 1 from vault.decrypted_secrets v
                 where v.name = 'submission_alert_secret' and v.decrypted_secret = secret) then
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
