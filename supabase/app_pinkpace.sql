-- Banco do app da Pink Pace (alunas) e do dashboard (admins).
-- Roda no mesmo projeto do Picnic, que também é o banco do sistema da Astarita.
-- Por isso o perfil de aluna só nasce de contas criadas pelo app da Pink Pace:
-- o app manda "nome" (ou "app": "pinkpace") nos dados do cadastro, e o sistema
-- da agência manda "name". Contas da agência nunca viram alunas.
-- Depende de pinkpace_admins e is_pinkpace_admin(), de inscricoes_picnic.sql.
-- Pode rodar de novo sem perder dados.

create table if not exists public.perfis (
  id uuid primary key references auth.users(id) on delete cascade,
  criado_em timestamptz not null default now(),
  nome text not null default '' check (char_length(nome) <= 120),
  email text,
  telefone text check (char_length(telefone) <= 30),
  foto_url text check (char_length(foto_url) <= 500),
  turma text check (char_length(turma) <= 60)
);

create or replace function public.criar_perfil()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if coalesce(new.raw_user_meta_data ? 'nome', false)
     or coalesce(new.raw_user_meta_data->>'app', '') = 'pinkpace' then
    insert into public.perfis (id, nome, email, telefone)
    values (new.id,
            coalesce(nullif(new.raw_user_meta_data->>'nome', ''), split_part(new.email, '@', 1)),
            new.email,
            new.raw_user_meta_data->>'telefone')
    on conflict (id) do nothing;
  end if;
  return new;
end;
$$;
revoke all on function public.criar_perfil() from public, anon, authenticated;
drop trigger if exists criar_perfil on auth.users;
create trigger criar_perfil after insert on auth.users for each row execute function public.criar_perfil();

-- Das contas que já existiam, só as admins da Pink Pace ganham perfil.
insert into public.perfis (id, nome, email)
select u.id, split_part(u.email, '@', 1), u.email
from auth.users u join public.pinkpace_admins a on a.user_id = u.id
on conflict (id) do nothing;

create table if not exists public.mensalidades (
  id bigint generated always as identity primary key,
  criado_em timestamptz not null default now(),
  aluna_id uuid not null references public.perfis(id) on delete cascade,
  referencia date not null,
  valor numeric(10,2) not null check (valor >= 0),
  vencimento date not null,
  status text not null default 'pendente' check (status in ('pendente', 'paga')),
  pago_em date,
  link_pagamento text check (char_length(link_pagamento) <= 500),
  unique (aluna_id, referencia)
);

create table if not exists public.eventos (
  id bigint generated always as identity primary key,
  criado_em timestamptz not null default now(),
  titulo text not null check (char_length(titulo) between 2 and 120),
  tipo text not null default 'Corrida' check (char_length(tipo) <= 40),
  data date not null,
  hora text check (char_length(hora) <= 10),
  local text check (char_length(local) <= 120),
  vagas integer check (vagas > 0)
);

create table if not exists public.inscricoes_evento (
  evento_id bigint not null references public.eventos(id) on delete cascade,
  aluna_id uuid not null references public.perfis(id) on delete cascade default auth.uid(),
  criado_em timestamptz not null default now(),
  primary key (evento_id, aluna_id)
);

create table if not exists public.treinos (
  id bigint generated always as identity primary key,
  criado_em timestamptz not null default now(),
  aluna_id uuid not null references public.perfis(id) on delete cascade default auth.uid(),
  autora text,
  km numeric(5,2) not null check (km > 0 and km <= 200),
  minutos integer not null check (minutos > 0 and minutos <= 1440),
  texto text check (char_length(texto) <= 500)
);

create or replace function public.treino_autora()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  new.aluna_id := auth.uid();
  select nome into new.autora from public.perfis where id = auth.uid();
  return new;
end;
$$;
revoke all on function public.treino_autora() from public, anon, authenticated;
drop trigger if exists treino_autora on public.treinos;
create trigger treino_autora before insert on public.treinos for each row execute function public.treino_autora();

create table if not exists public.aplausos (
  treino_id bigint not null references public.treinos(id) on delete cascade,
  aluna_id uuid not null references public.perfis(id) on delete cascade default auth.uid(),
  primary key (treino_id, aluna_id)
);

create table if not exists public.avisos (
  id bigint generated always as identity primary key,
  criado_em timestamptz not null default now(),
  titulo text not null check (char_length(titulo) between 2 and 120),
  texto text not null check (char_length(texto) <= 2000)
);

alter table public.perfis enable row level security;
alter table public.mensalidades enable row level security;
alter table public.eventos enable row level security;
alter table public.inscricoes_evento enable row level security;
alter table public.treinos enable row level security;
alter table public.aplausos enable row level security;
alter table public.avisos enable row level security;

revoke all on public.perfis, public.mensalidades, public.eventos, public.inscricoes_evento,
  public.treinos, public.aplausos, public.avisos from anon;
grant select, update on public.perfis to authenticated;
grant select, insert, update, delete on public.mensalidades, public.eventos, public.avisos to authenticated;
grant select, insert, delete on public.inscricoes_evento, public.treinos, public.aplausos to authenticated;

drop policy if exists "perfil: a própria ou admin lê" on public.perfis;
create policy "perfil: a própria ou admin lê" on public.perfis for select to authenticated
  using (id = auth.uid() or public.is_pinkpace_admin());
drop policy if exists "perfil: a própria ou admin edita" on public.perfis;
create policy "perfil: a própria ou admin edita" on public.perfis for update to authenticated
  using (id = auth.uid() or public.is_pinkpace_admin()) with check (id = auth.uid() or public.is_pinkpace_admin());

drop policy if exists "mensalidade: a própria lê" on public.mensalidades;
create policy "mensalidade: a própria lê" on public.mensalidades for select to authenticated
  using (aluna_id = auth.uid() or public.is_pinkpace_admin());
drop policy if exists "mensalidade: admin escreve" on public.mensalidades;
create policy "mensalidade: admin escreve" on public.mensalidades for all to authenticated
  using (public.is_pinkpace_admin()) with check (public.is_pinkpace_admin());

drop policy if exists "eventos: todas leem" on public.eventos;
create policy "eventos: todas leem" on public.eventos for select to authenticated
  using (exists (select 1 from public.perfis where id = auth.uid()) or public.is_pinkpace_admin());
drop policy if exists "eventos: admin escreve" on public.eventos;
create policy "eventos: admin escreve" on public.eventos for all to authenticated
  using (public.is_pinkpace_admin()) with check (public.is_pinkpace_admin());

drop policy if exists "inscrição: a própria ou admin lê" on public.inscricoes_evento;
create policy "inscrição: a própria ou admin lê" on public.inscricoes_evento for select to authenticated
  using (aluna_id = auth.uid() or public.is_pinkpace_admin());
drop policy if exists "inscrição: a própria entra" on public.inscricoes_evento;
create policy "inscrição: a própria entra" on public.inscricoes_evento for insert to authenticated
  with check (aluna_id = auth.uid());
drop policy if exists "inscrição: a própria ou admin sai" on public.inscricoes_evento;
create policy "inscrição: a própria ou admin sai" on public.inscricoes_evento for delete to authenticated
  using (aluna_id = auth.uid() or public.is_pinkpace_admin());

drop policy if exists "treinos: todas leem" on public.treinos;
create policy "treinos: todas leem" on public.treinos for select to authenticated
  using (exists (select 1 from public.perfis where id = auth.uid()) or public.is_pinkpace_admin());
drop policy if exists "treinos: a própria posta" on public.treinos;
create policy "treinos: a própria posta" on public.treinos for insert to authenticated
  with check (exists (select 1 from public.perfis where id = auth.uid()));
drop policy if exists "treinos: a própria ou admin apaga" on public.treinos;
create policy "treinos: a própria ou admin apaga" on public.treinos for delete to authenticated
  using (aluna_id = auth.uid() or public.is_pinkpace_admin());

drop policy if exists "aplausos: todas leem" on public.aplausos;
create policy "aplausos: todas leem" on public.aplausos for select to authenticated
  using (exists (select 1 from public.perfis where id = auth.uid()) or public.is_pinkpace_admin());
drop policy if exists "aplausos: a própria aplaude" on public.aplausos;
create policy "aplausos: a própria aplaude" on public.aplausos for insert to authenticated with check (aluna_id = auth.uid());
drop policy if exists "aplausos: a própria desfaz" on public.aplausos;
create policy "aplausos: a própria desfaz" on public.aplausos for delete to authenticated using (aluna_id = auth.uid());

drop policy if exists "avisos: todas leem" on public.avisos;
create policy "avisos: todas leem" on public.avisos for select to authenticated
  using (exists (select 1 from public.perfis where id = auth.uid()) or public.is_pinkpace_admin());
drop policy if exists "avisos: admin escreve" on public.avisos;
create policy "avisos: admin escreve" on public.avisos for all to authenticated
  using (public.is_pinkpace_admin()) with check (public.is_pinkpace_admin());

create or replace function public.inscritas_eventos()
returns table (evento_id bigint, total integer)
language sql stable security definer set search_path = public as $$
  select evento_id, count(*)::int from public.inscricoes_evento group by evento_id;
$$;
revoke all on function public.inscritas_eventos() from public, anon;
grant execute on function public.inscritas_eventos() to authenticated;

create or replace function public.gerar_mensalidades(p_referencia date, p_valor numeric, p_vencimento date, p_link text default null)
returns integer language plpgsql security definer set search_path = public as $$
declare n integer;
begin
  if not public.is_pinkpace_admin() then raise exception 'somente_admin' using errcode = '42501'; end if;
  insert into public.mensalidades (aluna_id, referencia, valor, vencimento, link_pagamento)
  select p.id, date_trunc('month', p_referencia)::date, p_valor, p_vencimento, nullif(p_link, '')
  from public.perfis p
  where not exists (select 1 from public.pinkpace_admins a where a.user_id = p.id)
  on conflict (aluna_id, referencia) do nothing;
  get diagnostics n = row_count;
  return n;
end;
$$;
revoke all on function public.gerar_mensalidades(date, numeric, date, text) from public, anon;
grant execute on function public.gerar_mensalidades(date, numeric, date, text) to authenticated;
