-- API di sola lettura per esportazioni, riepiloghi e sincronizzazione.

create or replace function public.app_mentoraggio_google_sheet(p_mentoraggio_id uuid default null)
returns setof public.mentoraggi_google_sheet
language sql stable security definer set search_path = public as $$
  select v.* from public.mentoraggi_google_sheet v
  where p_mentoraggio_id is null or v.mentoraggio_id = p_mentoraggio_id;
$$;

create or replace function public.app_mentoraggio_riepilogo(p_anno_accademico text default null)
returns jsonb language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'mentoraggi', count(*),
    'visite', coalesce(sum(jsonb_array_length(coalesce(m.data_visita, '[]'::jsonb))), 0),
    'focus_group', count(*) filter (where m.data_focus_group is not null),
    'incontro_finale', count(*) filter (where m.data_incontro_finale is not null)
  )
  from public.mentoraggi m
  where p_anno_accademico is null or m.anno_accademico::text = p_anno_accademico;
$$;

revoke all on function public.app_mentoraggio_google_sheet(uuid), public.app_mentoraggio_riepilogo(text) from public, anon;
grant execute on function public.app_mentoraggio_google_sheet(uuid), public.app_mentoraggio_riepilogo(text) to authenticated;
