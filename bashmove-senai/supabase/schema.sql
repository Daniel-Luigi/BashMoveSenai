-- BashMove SENAI: schema inicial. Execute no SQL Editor do Supabase.
create extension if not exists pgcrypto;

create type public.account_role as enum ('super_admin','admin','student','teacher','instructor','staff');
create type public.item_condition as enum ('new','like_new','good','fair','service');
create type public.listing_status as enum ('active','reserved','completed','paused','removed');
create type public.offer_status as enum ('pending','countered','accepted','rejected','withdrawn','completed','disputed');
create type public.report_status as enum ('open','reviewing','resolved','dismissed');

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  ra text not null unique,
  email text not null,
  role public.account_role not null default 'student',
  avatar_url text,
  bio text,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint profiles_name_len check (char_length(full_name) between 2 and 90),
  constraint profiles_ra_len check (char_length(ra) between 2 and 40)
);
create index profiles_name_idx on public.profiles using gin (to_tsvector('simple', full_name));

create table public.inventory_items (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  title text not null,
  description text not null default '',
  condition public.item_condition not null default 'good',
  image_url text,
  available boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint inventory_title_len check (char_length(title) between 2 and 100)
);
create index inventory_owner_idx on public.inventory_items(owner_id);

create table public.listings (
  id uuid primary key default gen_random_uuid(),
  owner_id uuid not null references public.profiles(id) on delete cascade,
  item_id uuid references public.inventory_items(id) on delete set null,
  title text not null,
  description text not null default '',
  category text not null default 'Outros',
  condition public.item_condition not null default 'good',
  image_url text,
  desired_text text not null default 'Aberto a propostas',
  listing_type text not null default 'item' check (listing_type in ('item','service')),
  status public.listing_status not null default 'active',
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);
create index listings_status_created_idx on public.listings(status, created_at desc);
create index listings_owner_idx on public.listings(owner_id);

create table public.offers (
  id uuid primary key default gen_random_uuid(),
  listing_id uuid not null references public.listings(id) on delete restrict,
  proposer_id uuid not null references public.profiles(id) on delete restrict,
  recipient_id uuid not null references public.profiles(id) on delete restrict,
  offered_item_ids uuid[] not null default '{}',
  message text not null default '',
  status public.offer_status not null default 'pending',
  parent_offer_id uuid references public.offers(id) on delete set null,
  countered_by uuid references public.profiles(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint offer_not_self check (proposer_id <> recipient_id)
);
create index offers_listing_idx on public.offers(listing_id, created_at desc);
create index offers_participants_idx on public.offers(proposer_id, recipient_id);

create table public.transactions (
  id uuid primary key default gen_random_uuid(),
  offer_id uuid not null unique references public.offers(id) on delete restrict,
  listing_id uuid not null references public.listings(id) on delete restrict,
  giver_id uuid not null references public.profiles(id) on delete restrict,
  receiver_id uuid not null references public.profiles(id) on delete restrict,
  given_summary jsonb not null default '[]'::jsonb,
  received_summary jsonb not null default '[]'::jsonb,
  status text not null default 'in_progress' check (status in ('in_progress','completed','disputed','cancelled')),
  giver_confirmed_at timestamptz,
  receiver_confirmed_at timestamptz,
  completed_at timestamptz,
  created_at timestamptz not null default now()
);
create index transactions_created_idx on public.transactions(created_at desc);
create index transactions_people_idx on public.transactions(giver_id, receiver_id);

create table public.reports (
  id uuid primary key default gen_random_uuid(),
  transaction_id uuid references public.transactions(id) on delete set null,
  reporter_id uuid not null references public.profiles(id) on delete restrict,
  reported_user_id uuid references public.profiles(id) on delete set null,
  reason text not null,
  details text not null default '',
  evidence_urls text[] not null default '{}',
  status public.report_status not null default 'open',
  admin_notes text,
  handled_by uuid references public.profiles(id) on delete set null,
  handled_at timestamptz,
  created_at timestamptz not null default now()
);
create index reports_created_idx on public.reports(created_at desc);

create table public.admin_audit_log (
  id bigint generated always as identity primary key,
  actor_id uuid references public.profiles(id) on delete set null,
  action text not null,
  target_type text not null,
  target_id text,
  metadata jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create or replace function public.is_admin()
returns boolean language sql stable security definer set search_path = public
as $$ select exists(select 1 from public.profiles p where p.id = auth.uid() and p.active and p.role in ('super_admin','admin')) $$;

create or replace function public.set_updated_at()
returns trigger language plpgsql as $$ begin new.updated_at = now(); return new; end $$;
create trigger profiles_updated before update on public.profiles for each row execute function public.set_updated_at();
create trigger inventory_updated before update on public.inventory_items for each row execute function public.set_updated_at();
create trigger listings_updated before update on public.listings for each row execute function public.set_updated_at();
create trigger offers_updated before update on public.offers for each row execute function public.set_updated_at();

alter table public.profiles enable row level security;
alter table public.inventory_items enable row level security;
alter table public.listings enable row level security;
alter table public.offers enable row level security;
alter table public.transactions enable row level security;
alter table public.reports enable row level security;
alter table public.admin_audit_log enable row level security;

-- Perfil público: apenas campos de perfil; RA é identificador institucional exibido publicamente conforme requisito.
create policy "profiles visible to authenticated" on public.profiles for select to authenticated using (active or public.is_admin());
create policy "admins manage profiles" on public.profiles for all to authenticated using (public.is_admin()) with check (public.is_admin());
revoke update on public.profiles from authenticated;
grant update (full_name, avatar_url, bio) on public.profiles to authenticated;
create policy "user edits own public profile fields" on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());

create policy "inventory visible to authenticated" on public.inventory_items for select to authenticated using (available or owner_id = auth.uid() or public.is_admin());
create policy "owners create inventory" on public.inventory_items for insert to authenticated with check (owner_id = auth.uid());
create policy "owners update inventory" on public.inventory_items for update to authenticated using (owner_id = auth.uid() or public.is_admin()) with check (owner_id = auth.uid() or public.is_admin());
create policy "owners delete inventory" on public.inventory_items for delete to authenticated using (owner_id = auth.uid() or public.is_admin());

create policy "active listings visible" on public.listings for select to authenticated using (status in ('active','reserved','completed') or owner_id = auth.uid() or public.is_admin());
create policy "users create listings" on public.listings for insert to authenticated with check (owner_id = auth.uid());
create policy "owners manage listings" on public.listings for update to authenticated using (owner_id = auth.uid() or public.is_admin()) with check (owner_id = auth.uid() or public.is_admin());
create policy "owners or admins delete listings" on public.listings for delete to authenticated using (owner_id = auth.uid() or public.is_admin());

create policy "offer participants and admins read" on public.offers for select to authenticated using (proposer_id = auth.uid() or recipient_id = auth.uid() or public.is_admin());
create policy "users create offers" on public.offers for insert to authenticated with check (proposer_id = auth.uid() and recipient_id <> auth.uid());
create policy "participants update offers" on public.offers for update to authenticated using (proposer_id = auth.uid() or recipient_id = auth.uid() or public.is_admin()) with check (proposer_id = auth.uid() or recipient_id = auth.uid() or public.is_admin());

create policy "transaction participants and admins read" on public.transactions for select to authenticated using (giver_id = auth.uid() or receiver_id = auth.uid() or public.is_admin());
create policy "transaction participants update confirmation" on public.transactions for update to authenticated using (giver_id = auth.uid() or receiver_id = auth.uid() or public.is_admin()) with check (giver_id = auth.uid() or receiver_id = auth.uid() or public.is_admin());
create policy "reporter and admins read reports" on public.reports for select to authenticated using (reporter_id = auth.uid() or public.is_admin());
create policy "users create reports" on public.reports for insert to authenticated with check (reporter_id = auth.uid());
create policy "admins manage reports" on public.reports for update to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "admins read audit" on public.admin_audit_log for select to authenticated using (public.is_admin());

-- Confirmação individual: a transação só é concluída após ambas as partes confirmarem.
create or replace function public.confirm_transaction(p_transaction_id uuid)
returns public.transactions language plpgsql security definer set search_path = public
as $$
declare t public.transactions;
begin
  select * into t from public.transactions where id = p_transaction_id for update;
  if not found or (auth.uid() <> t.giver_id and auth.uid() <> t.receiver_id and not public.is_admin()) then
    raise exception 'Transação não encontrada ou sem permissão';
  end if;
  if auth.uid() = t.giver_id then update public.transactions set giver_confirmed_at = coalesce(giver_confirmed_at, now()) where id = p_transaction_id;
  elsif auth.uid() = t.receiver_id then update public.transactions set receiver_confirmed_at = coalesce(receiver_confirmed_at, now()) where id = p_transaction_id; end if;
  update public.transactions set status = case when giver_confirmed_at is not null and receiver_confirmed_at is not null then 'completed' else status end,
    completed_at = case when giver_confirmed_at is not null and receiver_confirmed_at is not null then now() else completed_at end
  where id = p_transaction_id returning * into t;
  if t.status = 'completed' then update public.listings set status = 'completed' where id = t.listing_id; update public.offers set status = 'completed' where id = t.offer_id; end if;
  return t;
end $$;
revoke all on function public.confirm_transaction(uuid) from public;
grant execute on function public.confirm_transaction(uuid) to authenticated;

-- Aceite atômico: cria a transação e reserva o anúncio numa única operação.
create or replace function public.accept_offer(p_offer_id uuid)
returns public.transactions language plpgsql security definer set search_path = public
as $$
declare o public.offers; l public.listings; t public.transactions; given jsonb; received jsonb;
begin
  select * into o from public.offers where id = p_offer_id for update;
  if not found or o.recipient_id <> auth.uid() then raise exception 'Oferta não encontrada ou sem permissão'; end if;
  select * into l from public.listings where id = o.listing_id for update;
  if l.status <> 'active' then raise exception 'Este anúncio não está mais disponível'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'title',i.title,'image_url',i.image_url)), '[]'::jsonb) into given
    from public.inventory_items i where i.id = any(o.offered_item_ids) and i.owner_id = o.proposer_id;
  if cardinality(o.offered_item_ids) > 0 and jsonb_array_length(given) <> cardinality(o.offered_item_ids) then raise exception 'Um ou mais itens oferecidos não pertencem ao usuário'; end if;
  received := jsonb_build_array(jsonb_build_object('title',l.title,'image_url',l.image_url));
  update public.offers set status = 'accepted' where id = p_offer_id;
  update public.listings set status = 'reserved' where id = l.id;
  insert into public.transactions(offer_id,listing_id,giver_id,receiver_id,given_summary,received_summary)
  values(o.id,l.id,o.proposer_id,o.recipient_id,given,received) returning * into t;
  return t;
end $$;
revoke all on function public.accept_offer(uuid) from public;
grant execute on function public.accept_offer(uuid) to authenticated;

-- Uploads: bucket privado para imagens de inventário e avatar. Arquivos servidos por URL assinada no frontend.
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('marketplace','marketplace',false,5242880,array['image/jpeg','image/png','image/webp'])
on conflict (id) do nothing;
create policy "authenticated read marketplace files" on storage.objects for select to authenticated using (bucket_id = 'marketplace');
create policy "users upload own folder" on storage.objects for insert to authenticated with check (bucket_id = 'marketplace' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "users update own folder" on storage.objects for update to authenticated using (bucket_id = 'marketplace' and (storage.foldername(name))[1] = auth.uid()::text) with check (bucket_id = 'marketplace' and (storage.foldername(name))[1] = auth.uid()::text);
create policy "users delete own folder" on storage.objects for delete to authenticated using (bucket_id = 'marketplace' and (storage.foldername(name))[1] = auth.uid()::text);

-- Valida que um anúncio só use item do próprio titular e que ofertas apontem para o dono do anúncio.
create or replace function public.validate_listing_item_owner()
returns trigger language plpgsql security definer set search_path = public
as $$
begin
  if new.item_id is not null and not exists(select 1 from public.inventory_items i where i.id = new.item_id and i.owner_id = new.owner_id) then
    raise exception 'O item selecionado não pertence ao titular do anúncio';
  end if;
  return new;
end $$;
create trigger listing_item_owner_guard before insert or update of item_id, owner_id on public.listings for each row execute function public.validate_listing_item_owner();

create or replace function public.validate_offer_target()
returns trigger language plpgsql security definer set search_path = public
as $$
declare l public.listings;
begin
  select * into l from public.listings where id = new.listing_id;
  if not found or l.status <> 'active' or l.owner_id <> new.recipient_id then
    raise exception 'O anúncio não está disponível ou o destinatário não é seu titular';
  end if;
  if new.proposer_id = l.owner_id then raise exception 'Não é possível ofertar no próprio anúncio'; end if;
  if cardinality(new.offered_item_ids) > 0 and exists(
    select 1 from unnest(new.offered_item_ids) as offered(id)
    left join public.inventory_items i on i.id = offered.id and i.owner_id = new.proposer_id and i.available = true
    where i.id is null
  ) then raise exception 'A oferta contém item que não pertence ao usuário ou não está disponível'; end if;
  return new;
end $$;
create trigger offer_target_guard before insert or update of listing_id, proposer_id, recipient_id, offered_item_ids on public.offers for each row execute function public.validate_offer_target();

-- O aceite também confere que a pessoa que aceitou é realmente dona do anúncio.
create or replace function public.accept_offer(p_offer_id uuid)
returns public.transactions language plpgsql security definer set search_path = public
as $$
declare o public.offers; l public.listings; t public.transactions; given jsonb; received jsonb;
begin
  select * into o from public.offers where id = p_offer_id for update;
  if not found then raise exception 'Oferta não encontrada'; end if;
  select * into l from public.listings where id = o.listing_id for update;
  if o.recipient_id <> auth.uid() or l.owner_id <> auth.uid() then raise exception 'Apenas o titular do anúncio pode aceitar'; end if;
  if l.status <> 'active' then raise exception 'Este anúncio não está mais disponível'; end if;
  select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'title',i.title,'image_url',i.image_url)), '[]'::jsonb) into given
    from public.inventory_items i where i.id = any(o.offered_item_ids) and i.owner_id = o.proposer_id and i.available = true;
  if cardinality(o.offered_item_ids) > 0 and jsonb_array_length(given) <> cardinality(o.offered_item_ids) then raise exception 'Um ou mais itens oferecidos não estão mais disponíveis'; end if;
  received := jsonb_build_array(jsonb_build_object('title',l.title,'image_url',l.image_url));
  update public.offers set status = 'accepted' where id = p_offer_id;
  update public.listings set status = 'reserved' where id = l.id;
  insert into public.transactions(offer_id,listing_id,giver_id,receiver_id,given_summary,received_summary)
  values(o.id,l.id,o.proposer_id,o.recipient_id,given,received) returning * into t;
  return t;
end $$;
revoke all on function public.accept_offer(uuid) from public;
grant execute on function public.accept_offer(uuid) to authenticated;

create or replace function public.validate_offer_target()
returns trigger language plpgsql security definer set search_path = public
as $$
declare l public.listings; parent public.offers;
begin
  select * into l from public.listings where id = new.listing_id;
  if not found or l.status <> 'active' then raise exception 'O anúncio não está disponível'; end if;
  if new.parent_offer_id is null then
    if l.owner_id <> new.recipient_id or new.proposer_id = l.owner_id then raise exception 'Destinatário inválido para este anúncio'; end if;
  else
    select * into parent from public.offers where id = new.parent_offer_id;
    if not found or parent.status not in ('pending','countered') or parent.listing_id <> new.listing_id then raise exception 'Oferta original não está disponível para contraoferta'; end if;
    if new.proposer_id <> l.owner_id or new.recipient_id <> parent.proposer_id then raise exception 'Contraoferta inválida'; end if;
  end if;
  if cardinality(new.offered_item_ids) > 0 and exists(
    select 1 from unnest(new.offered_item_ids) as offered(id)
    left join public.inventory_items i on i.id = offered.id and i.owner_id = new.proposer_id and i.available = true
    where i.id is null
  ) then raise exception 'A oferta contém item que não pertence ao usuário ou não está disponível'; end if;
  return new;
end $$;

create or replace function public.accept_offer(p_offer_id uuid)
returns public.transactions language plpgsql security definer set search_path = public
as $$
declare o public.offers; l public.listings; parent public.offers; t public.transactions; offered jsonb; listing_item jsonb; giver uuid; receiver uuid; given jsonb; received jsonb;
begin
  select * into o from public.offers where id = p_offer_id for update;
  if not found then raise exception 'Oferta não encontrada'; end if;
  select * into l from public.listings where id = o.listing_id for update;
  if l.status <> 'active' then raise exception 'Este anúncio não está mais disponível'; end if;
  if o.parent_offer_id is null then
    if o.recipient_id <> auth.uid() or l.owner_id <> auth.uid() then raise exception 'Apenas o titular do anúncio pode aceitar'; end if;
    giver := o.proposer_id; receiver := o.recipient_id;
    select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'title',i.title,'image_url',i.image_url)), '[]'::jsonb) into given from public.inventory_items i where i.id = any(o.offered_item_ids) and i.owner_id = o.proposer_id and i.available = true;
    listing_item := jsonb_build_array(jsonb_build_object('title',l.title,'image_url',l.image_url)); received := listing_item;
  else
    select * into parent from public.offers where id = o.parent_offer_id;
    if o.recipient_id <> auth.uid() or o.proposer_id <> l.owner_id or parent.proposer_id <> auth.uid() or parent.recipient_id <> l.owner_id then raise exception 'Apenas o destinatário da contraoferta pode aceitá-la'; end if;
    giver := o.proposer_id; receiver := o.recipient_id;
    listing_item := jsonb_build_array(jsonb_build_object('title',l.title,'image_url',l.image_url));
    select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'title',i.title,'image_url',i.image_url)), '[]'::jsonb) into offered from public.inventory_items i where i.id = any(o.offered_item_ids) and i.owner_id = o.proposer_id and i.available = true;
    given := listing_item; received := offered;
    update public.offers set status = 'countered' where id = parent.id;
  end if;
  if cardinality(o.offered_item_ids) > 0 and jsonb_array_length(case when o.parent_offer_id is null then given else received end) <> cardinality(o.offered_item_ids) then raise exception 'Um ou mais itens oferecidos não estão mais disponíveis'; end if;
  update public.offers set status = 'accepted' where id = p_offer_id;
  update public.listings set status = 'reserved' where id = l.id;
  insert into public.transactions(offer_id,listing_id,giver_id,receiver_id,given_summary,received_summary) values(o.id,l.id,giver,receiver,given,received) returning * into t;
  return t;
end $$;
revoke all on function public.accept_offer(uuid) from public;
grant execute on function public.accept_offer(uuid) to authenticated;

-- Email é dado privado: o cliente autenticado só pode consultar os campos públicos do perfil.
revoke select on public.profiles from authenticated;
grant select (id,full_name,ra,role,avatar_url,bio,active,created_at,updated_at) on public.profiles to authenticated;

create or replace function public.accept_offer(p_offer_id uuid)
returns public.transactions language plpgsql security definer set search_path = public
as $$
declare o public.offers; l public.listings; parent public.offers; t public.transactions; offered jsonb; parent_items jsonb; listing_item jsonb; giver uuid; receiver uuid; given jsonb; received jsonb;
begin
  select * into o from public.offers where id = p_offer_id for update;
  if not found then raise exception 'Oferta não encontrada'; end if;
  select * into l from public.listings where id = o.listing_id for update;
  if l.status <> 'active' then raise exception 'Este anúncio não está mais disponível'; end if;
  listing_item := jsonb_build_array(jsonb_build_object('id',l.item_id,'title',l.title,'image_url',l.image_url));
  if o.parent_offer_id is null then
    if o.recipient_id <> auth.uid() or l.owner_id <> auth.uid() then raise exception 'Apenas o titular do anúncio pode aceitar'; end if;
    giver := o.proposer_id; receiver := o.recipient_id;
    select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'title',i.title,'image_url',i.image_url)), '[]'::jsonb) into given from public.inventory_items i where i.id = any(o.offered_item_ids) and i.owner_id = o.proposer_id and i.available = true;
    received := listing_item;
  else
    select * into parent from public.offers where id = o.parent_offer_id;
    if o.recipient_id <> auth.uid() or o.proposer_id <> l.owner_id or parent.proposer_id <> auth.uid() or parent.recipient_id <> l.owner_id then raise exception 'Apenas o destinatário da contraoferta pode aceitá-la'; end if;
    giver := o.proposer_id; receiver := o.recipient_id;
    select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'title',i.title,'image_url',i.image_url)), '[]'::jsonb) into offered from public.inventory_items i where i.id = any(o.offered_item_ids) and i.owner_id = o.proposer_id and i.available = true;
    select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'title',i.title,'image_url',i.image_url)), '[]'::jsonb) into parent_items from public.inventory_items i where i.id = any(parent.offered_item_ids) and i.owner_id = parent.proposer_id and i.available = true;
    given := listing_item || offered; received := parent_items;
    update public.offers set status = 'countered' where id = parent.id;
  end if;
  if cardinality(o.offered_item_ids) > 0 and jsonb_array_length(case when o.parent_offer_id is null then given else offered end) < cardinality(o.offered_item_ids) then raise exception 'Um ou mais itens oferecidos não estão mais disponíveis'; end if;
  if o.parent_offer_id is not null and cardinality(parent.offered_item_ids) > 0 and jsonb_array_length(received) < cardinality(parent.offered_item_ids) then raise exception 'Um ou mais itens da oferta original não estão mais disponíveis'; end if;
  update public.offers set status = 'accepted' where id = p_offer_id;
  update public.listings set status = 'reserved' where id = l.id;
  insert into public.transactions(offer_id,listing_id,giver_id,receiver_id,given_summary,received_summary) values(o.id,l.id,giver,receiver,given,received) returning * into t;
  return t;
end $$;
revoke all on function public.accept_offer(uuid) from public;
grant execute on function public.accept_offer(uuid) to authenticated;

create or replace function public.confirm_transaction(p_transaction_id uuid)
returns public.transactions language plpgsql security definer set search_path = public
as $$
declare t public.transactions; o public.offers; parent public.offers; l public.listings;
begin
  select * into t from public.transactions where id = p_transaction_id for update;
  if not found or (auth.uid() <> t.giver_id and auth.uid() <> t.receiver_id and not public.is_admin()) then raise exception 'Transação não encontrada ou sem permissão'; end if;
  if auth.uid() = t.giver_id then update public.transactions set giver_confirmed_at = coalesce(giver_confirmed_at, now()) where id = p_transaction_id;
  elsif auth.uid() = t.receiver_id then update public.transactions set receiver_confirmed_at = coalesce(receiver_confirmed_at, now()) where id = p_transaction_id; end if;
  update public.transactions set status = case when giver_confirmed_at is not null and receiver_confirmed_at is not null then 'completed' else status end,
    completed_at = case when giver_confirmed_at is not null and receiver_confirmed_at is not null then now() else completed_at end
  where id = p_transaction_id returning * into t;
  if t.status = 'completed' then
    select * into o from public.offers where id = t.offer_id;
    select * into l from public.listings where id = t.listing_id;
    if o.parent_offer_id is null then
      update public.inventory_items set owner_id = t.receiver_id, available = true where id = any(o.offered_item_ids);
      if l.item_id is not null then update public.inventory_items set owner_id = t.giver_id, available = true where id = l.item_id; end if;
    else
      select * into parent from public.offers where id = o.parent_offer_id;
      update public.inventory_items set owner_id = t.receiver_id, available = true where id = any(o.offered_item_ids);
      if l.item_id is not null then update public.inventory_items set owner_id = t.receiver_id, available = true where id = l.item_id; end if;
      update public.inventory_items set owner_id = t.giver_id, available = true where id = any(parent.offered_item_ids);
    end if;
    update public.listings set status = 'completed' where id = t.listing_id;
    update public.offers set status = 'completed' where id = t.offer_id;
  end if;
  return t;
end $$;
revoke all on function public.confirm_transaction(uuid) from public;
grant execute on function public.confirm_transaction(uuid) to authenticated;
update storage.buckets set public = true where id = 'marketplace';

-- Contraoferta atualiza a proposta anterior no servidor; o cliente não altera estados críticos diretamente.
create or replace function public.mark_parent_offer_countered()
returns trigger language plpgsql security definer set search_path = public
as $$ begin
  if new.parent_offer_id is not null then
    update public.offers set status = 'countered', countered_by = new.proposer_id where id = new.parent_offer_id;
  end if;
  return new;
end $$;
create trigger counter_offer_parent after insert on public.offers for each row execute function public.mark_parent_offer_countered();

create or replace function public.reject_offer(p_offer_id uuid)
returns void language plpgsql security definer set search_path = public
as $$ declare o public.offers;
begin
  select * into o from public.offers where id = p_offer_id for update;
  if not found or o.recipient_id <> auth.uid() or o.status not in ('pending','countered') then raise exception 'Oferta não encontrada ou sem permissão'; end if;
  update public.offers set status = 'rejected' where id = p_offer_id;
end $$;
revoke all on function public.reject_offer(uuid) from public;
grant execute on function public.reject_offer(uuid) to authenticated;

drop policy if exists "participants update offers" on public.offers;
revoke update on public.offers from authenticated;
drop policy if exists "transaction participants update confirmation" on public.transactions;
revoke update on public.transactions from authenticated;

-- Reserva também os itens envolvidos para impedir que sejam aceitos em duas trocas simultâneas.
create or replace function public.accept_offer(p_offer_id uuid)
returns public.transactions language plpgsql security definer set search_path = public
as $$
declare o public.offers; l public.listings; parent public.offers; t public.transactions; offered jsonb; parent_items jsonb; listing_item jsonb; giver uuid; receiver uuid; given jsonb; received jsonb;
begin
  select * into o from public.offers where id = p_offer_id for update;
  if not found then raise exception 'Oferta não encontrada'; end if;
  select * into l from public.listings where id = o.listing_id for update;
  if l.status <> 'active' then raise exception 'Este anúncio não está mais disponível'; end if;
  listing_item := jsonb_build_array(jsonb_build_object('id',l.item_id,'title',l.title,'image_url',l.image_url));
  if o.parent_offer_id is null then
    if o.recipient_id <> auth.uid() or l.owner_id <> auth.uid() then raise exception 'Apenas o titular do anúncio pode aceitar'; end if;
    giver := o.proposer_id; receiver := o.recipient_id;
    select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'title',i.title,'image_url',i.image_url)), '[]'::jsonb) into given from public.inventory_items i where i.id = any(o.offered_item_ids) and i.owner_id = o.proposer_id and i.available = true;
    received := listing_item;
  else
    select * into parent from public.offers where id = o.parent_offer_id for update;
    if o.recipient_id <> auth.uid() or o.proposer_id <> l.owner_id or parent.proposer_id <> auth.uid() or parent.recipient_id <> l.owner_id then raise exception 'Apenas o destinatário da contraoferta pode aceitá-la'; end if;
    giver := o.proposer_id; receiver := o.recipient_id;
    select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'title',i.title,'image_url',i.image_url)), '[]'::jsonb) into offered from public.inventory_items i where i.id = any(o.offered_item_ids) and i.owner_id = o.proposer_id and i.available = true;
    select coalesce(jsonb_agg(jsonb_build_object('id',i.id,'title',i.title,'image_url',i.image_url)), '[]'::jsonb) into parent_items from public.inventory_items i where i.id = any(parent.offered_item_ids) and i.owner_id = parent.proposer_id and i.available = true;
    given := listing_item || offered; received := parent_items;
  end if;
  if o.parent_offer_id is null and cardinality(o.offered_item_ids) > 0 and jsonb_array_length(given) <> cardinality(o.offered_item_ids) then raise exception 'Um ou mais itens oferecidos não estão mais disponíveis'; end if;
  if o.parent_offer_id is not null and cardinality(o.offered_item_ids) > 0 and jsonb_array_length(offered) <> cardinality(o.offered_item_ids) then raise exception 'Um ou mais itens da contraoferta não estão mais disponíveis'; end if;
  if o.parent_offer_id is not null and cardinality(parent.offered_item_ids) > 0 and jsonb_array_length(received) <> cardinality(parent.offered_item_ids) then raise exception 'Um ou mais itens da oferta original não estão mais disponíveis'; end if;
  update public.inventory_items set available = false where id = any(o.offered_item_ids);
  if o.parent_offer_id is not null then update public.inventory_items set available = false where id = any(parent.offered_item_ids); end if;
  if l.item_id is not null then update public.inventory_items set available = false where id = l.item_id; end if;
  update public.offers set status = 'accepted' where id = p_offer_id;
  update public.listings set status = 'reserved' where id = l.id;
  insert into public.transactions(offer_id,listing_id,giver_id,receiver_id,given_summary,received_summary) values(o.id,l.id,giver,receiver,given,received) returning * into t;
  return t;
end $$;
revoke all on function public.accept_offer(uuid) from public;
grant execute on function public.accept_offer(uuid) to authenticated;

-- Privilégios SQL explícitos para os papéis usados pelo cliente; RLS continua sendo a barreira de linha.
grant select, insert, update, delete on public.inventory_items to authenticated;
grant select, insert, update, delete on public.listings to authenticated;
grant select, insert on public.offers to authenticated;
grant select on public.transactions to authenticated;
grant select, insert, update on public.reports to authenticated;
grant select on public.admin_audit_log to authenticated;
