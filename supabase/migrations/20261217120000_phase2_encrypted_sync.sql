-- Body X, phase 2 : synchronisation chiffrée de bout en bout du journal.
--
-- Le serveur ne stocke que des données opaques : chaque rencontre/personne est
-- chiffrée sur l'appareil (AES-256-GCM) avant l'envoi. Aucune colonne ne contient
-- de donnée du journal en clair. Les métadonnées visibles se limitent à
-- l'identifiant de l'enregistrement, son type, sa date de modification et un
-- indicateur de suppression.

-- Clé de chiffrement du journal, elle-même chiffrée (« enveloppée ») sur l'appareil
-- avec le code de récupération de l'utilisateur. Le serveur ne peut pas l'ouvrir.
create table public.key_bundles (
  user_id      uuid primary key references auth.users (id) on delete cascade,
  wrapped_key  bytea       not null check (octet_length(wrapped_key) between 32 and 256),
  kdf_salt     bytea       not null check (octet_length(kdf_salt) between 16 and 64),
  kdf_info     text        not null default 'bodyx-key-v1' check (char_length(kdf_info) <= 64),
  created_at   timestamptz not null default now(),
  updated_at   timestamptz not null default now()
);

create table public.sync_records (
  user_id      uuid        not null references auth.users (id) on delete cascade,
  record_id    uuid        not null,
  kind         text        not null check (kind in ('encounter', 'person')),
  payload      bytea       not null check (octet_length(payload) between 29 and 4194304),
  modified_at  timestamptz not null,
  deleted      boolean     not null default false,
  seq          bigint      not null,
  primary key (user_id, record_id)
);

create sequence public.sync_records_seq;
alter sequence public.sync_records_seq owned by public.sync_records.seq;

create index sync_records_user_seq_idx on public.sync_records (user_id, seq);

-- Numéro de séquence serveur (curseur de lecture) + résolution des conflits :
-- la version la plus récente (modified_at) gagne ; une écriture plus ancienne est ignorée.
create function public.sync_records_before_write()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if tg_op = 'UPDATE' and new.modified_at < old.modified_at then
    return null;
  end if;
  new.seq := nextval('public.sync_records_seq');
  return new;
end;
$$;

revoke execute on function public.sync_records_before_write() from public, anon, authenticated;

create trigger sync_records_before_write
before insert or update on public.sync_records
for each row execute function public.sync_records_before_write();

create function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  new.updated_at := now();
  return new;
end;
$$;

revoke execute on function public.touch_updated_at() from public, anon, authenticated;

create trigger key_bundles_touch
before update on public.key_bundles
for each row execute function public.touch_updated_at();

-- Sécurité : RLS stricte, chaque utilisateur ne voit que ses lignes.
alter table public.key_bundles  enable row level security;
alter table public.sync_records enable row level security;

revoke all on public.key_bundles, public.sync_records from anon, authenticated;
grant select, insert, update, delete on public.key_bundles, public.sync_records to authenticated;
revoke all on sequence public.sync_records_seq from anon, authenticated;

create policy key_bundles_own on public.key_bundles
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);

create policy sync_records_own on public.sync_records
  for all to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
