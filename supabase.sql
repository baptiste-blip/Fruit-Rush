-- =====================================================================
-- ZYLA Fruit Rush : base du classement (à coller dans Supabase > SQL Editor > Run)
-- Le script peut être relancé sans risque : il ne supprime aucun score.
-- =====================================================================

create extension if not exists pgcrypto;

create table if not exists public.zyla_players (
  device_id      uuid primary key,          -- identifiant aléatoire du téléphone
  first          text not null,
  last           text not null,
  name_key       text not null unique,      -- prénom + nom normalisés : un seul joueur par nom
  best           integer not null default 0,
  tries          integer not null default 0,
  try_token      uuid,                      -- jeton de la partie en cours
  try_started_at timestamptz,
  updated_at     timestamptz not null default now()
);
-- début de la série d'essais en cours (les essais reviennent 1 h après)
alter table public.zyla_players add column if not exists window_start timestamptz;

-- Personne ne lit ni n'écrit la table directement depuis le site :
-- tout passe par les 4 fonctions ci-dessous, qui contrôlent essais et scores.
alter table public.zyla_players enable row level security;
revoke all on public.zyla_players from anon, authenticated;

-- Réglages de l'événement
drop function if exists public.zyla_settings();
create or replace function public.zyla_settings(out max_tries int, out window_minutes int, out min_seconds int, out max_score int, out ends_at timestamptz)
language sql stable as $$
  select 10,        -- essais par période
         60,        -- durée de la période, en minutes
         85,        -- une partie dure au moins 85 s
         2000000,   -- score maximum accepté
         timestamptz '2026-12-11 10:30:00 Europe/Brussels'   -- fin du jeu : vendredi 11 décembre, 10h30
$$;

-- vrai si la série d'essais est terminée (ou jamais commencée)
create or replace function public.zyla_window_open(p_start timestamptz) returns boolean
language sql stable as $$
  select p_start is null or now() >= p_start + make_interval(mins => (select window_minutes from public.zyla_settings()))
$$;

create or replace function public.zyla_name_key(f text, l text) returns text
language sql immutable as $$
  select lower(regexp_replace(trim(f), '\s+', ' ', 'g')) || '|' || lower(regexp_replace(trim(l), '\s+', ' ', 'g'))
$$;

-- Infos du joueur sur ce téléphone
create or replace function public.zyla_me(p_device uuid) returns json
language sql stable security definer set search_path = public as $$
  select json_build_object('first', first, 'last', last, 'best', best,
           'tries', case when zyla_window_open(window_start) then 0 else tries end,
           'next_at', case when zyla_window_open(window_start) then null
                           else window_start + make_interval(mins => (select window_minutes from zyla_settings())) end)
  from zyla_players where device_id = p_device
$$;

-- Début d'une partie : compte l'essai et donne un jeton
create or replace function public.zyla_start_try(p_device uuid, p_first text, p_last text) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_first text := left(trim(coalesce(p_first, '')), 30);
  v_last  text := left(trim(coalesce(p_last, '')), 30);
  v_key   text;
  v_p     zyla_players;
  v_token uuid := gen_random_uuid();
  v_max   int := (select max_tries from zyla_settings());
  v_win   interval := make_interval(mins => (select window_minutes from zyla_settings()));
begin
  if now() >= (select ends_at from zyla_settings()) then
    return json_build_object('ok', false, 'reason', 'closed');
  end if;
  if v_first = '' or v_last = '' then
    return json_build_object('ok', false, 'reason', 'name_missing');
  end if;
  v_key := zyla_name_key(v_first, v_last);

  select * into v_p from zyla_players where device_id = p_device for update;

  if not found then
    if exists (select 1 from zyla_players where name_key = v_key) then
      return json_build_object('ok', false, 'reason', 'name_taken');
    end if;
    begin
      insert into zyla_players (device_id, first, last, name_key, tries, try_token, try_started_at, window_start)
      values (p_device, v_first, v_last, v_key, 1, v_token, now(), now());
    exception when unique_violation then
      return json_build_object('ok', false, 'reason', 'name_taken');
    end;
    return json_build_object('ok', true, 'token', v_token, 'tries', 1, 'next_at', now() + v_win);
  end if;

  -- nouvelle série d'essais si l'heure est passée
  if zyla_window_open(v_p.window_start) then
    v_p.tries := 0; v_p.window_start := now();
  end if;
  if v_p.tries >= v_max then
    return json_build_object('ok', false, 'reason', 'no_tries', 'tries', v_p.tries, 'next_at', v_p.window_start + v_win);
  end if;
  if v_p.name_key <> v_key and exists (select 1 from zyla_players where name_key = v_key) then
    return json_build_object('ok', false, 'reason', 'name_taken');
  end if;

  update zyla_players
     set first = v_first, last = v_last, name_key = v_key,
         tries = v_p.tries + 1, window_start = v_p.window_start, try_token = v_token, try_started_at = now()
   where device_id = p_device;
  return json_build_object('ok', true, 'token', v_token, 'tries', v_p.tries + 1, 'next_at', v_p.window_start + v_win);
end $$;

-- Fin d'une partie : enregistre le score si la partie est crédible
create or replace function public.zyla_submit(p_device uuid, p_token uuid, p_score int) returns json
language plpgsql security definer set search_path = public as $$
declare
  v_p       zyla_players;
  v_elapsed double precision;
  v_set     record := zyla_settings();
  v_best    int;
begin
  select * into v_p from zyla_players where device_id = p_device for update;
  if not found or v_p.try_token is null or v_p.try_token <> p_token then
    return json_build_object('ok', false, 'reason', 'bad_token');
  end if;

  v_elapsed := extract(epoch from now() - v_p.try_started_at);
  if v_elapsed < v_set.min_seconds then
    return json_build_object('ok', false, 'reason', 'too_fast');
  end if;
  if v_elapsed > 3600 or p_score < 0 or p_score > v_set.max_score then
    update zyla_players set try_token = null where device_id = p_device;
    return json_build_object('ok', false, 'reason', 'rejected');
  end if;

  update zyla_players
     set best = greatest(best, p_score),
         updated_at = case when p_score > best then now() else updated_at end,
         try_token = null
   where device_id = p_device
  returning best into v_best;
  return json_build_object('ok', true, 'best', v_best);
end $$;

-- Classement : top 40, nombre de joueurs et place du joueur
create or replace function public.zyla_leaderboard(p_device uuid) returns json
language sql stable security definer set search_path = public as $$
  with ranked as (
    select device_id, first, last, best,
           row_number() over (order by best desc, updated_at asc) as rk
    from zyla_players where best > 0
  )
  select json_build_object(
    'total', (select count(*) from ranked),
    'top', coalesce((select json_agg(json_build_object('first', first, 'last', last, 'best', best, 'me', device_id = p_device) order by rk)
                     from (select * from ranked order by rk limit 40) t), '[]'::json),
    'me', (select json_build_object('rank', rk, 'best', best) from ranked where device_id = p_device)
  )
$$;

revoke execute on function public.zyla_me(uuid), public.zyla_start_try(uuid, text, text),
  public.zyla_submit(uuid, uuid, int), public.zyla_leaderboard(uuid) from public;
grant execute on function public.zyla_me(uuid), public.zyla_start_try(uuid, text, text),
  public.zyla_submit(uuid, uuid, int), public.zyla_leaderboard(uuid) to anon, authenticated;

-- =====================================================================
-- Commandes utiles pour l'organisateur (à lancer une par une si besoin)
-- =====================================================================
-- Voir le classement complet :
--   select first, last, best, tries from public.zyla_players order by best desc;
-- Tout remettre à zéro avant l'événement (efface les scores de test) :
--   delete from public.zyla_players;
-- Rendre ses essais à quelqu'un tout de suite (garde son meilleur score) :
--   update public.zyla_players set tries = 0, window_start = null where name_key = public.zyla_name_key('Prénom', 'Nom');
-- Libérer un nom (la personne a changé de téléphone ; efface son score) :
--   delete from public.zyla_players where name_key = public.zyla_name_key('Prénom', 'Nom');
