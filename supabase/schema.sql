-- Lumi Foco: tabelas do Supabase
-- Cole tudo no Supabase em: SQL Editor > New query > Run

-- Assinaturas: gravadas SOMENTE pela função greenn-webhook (com a chave de serviço).
-- Guardamos o mínimo: e-mail do comprador e situação da assinatura (LGPD).
create table if not exists public.assinaturas (
  email         text primary key,          -- e-mail usado na compra da Greenn (minúsculo)
  ativo         boolean not null default false,
  status        text,                      -- último status recebido da Greenn
  produto_id    text,
  contrato_id   text,
  fim_periodo   text,                      -- contract.current_period_end enviado pela Greenn
  atualizado_em timestamptz not null default now()
);
alter table public.assinaturas enable row level security;

-- Cada responsável só lê a assinatura do próprio e-mail. Ninguém grava pelo app.
drop policy if exists "ler propria assinatura" on public.assinaturas;
create policy "ler propria assinatura" on public.assinaturas
  for select to authenticated
  using (email = lower(auth.jwt() ->> 'email'));

-- Progresso da criança: um registro por conta, para os pais verem em qualquer aparelho.
create table if not exists public.progresso (
  user_id       uuid primary key references auth.users(id) on delete cascade,
  dados         jsonb not null,
  atualizado_em timestamptz not null default now()
);
alter table public.progresso enable row level security;

drop policy if exists "ler proprio progresso" on public.progresso;
create policy "ler proprio progresso" on public.progresso
  for select to authenticated using (user_id = auth.uid());

drop policy if exists "criar proprio progresso" on public.progresso;
create policy "criar proprio progresso" on public.progresso
  for insert to authenticated with check (user_id = auth.uid());

drop policy if exists "atualizar proprio progresso" on public.progresso;
create policy "atualizar proprio progresso" on public.progresso
  for update to authenticated using (user_id = auth.uid()) with check (user_id = auth.uid());

-- Permissões da API (projetos novos não expõem tabelas automaticamente).
-- O app (usuário logado) só lê a assinatura e lê/grava o próprio progresso;
-- a função do webhook usa a chave de serviço (service_role).
revoke all on public.assinaturas from anon, authenticated;
revoke all on public.progresso   from anon, authenticated;
grant select                 on public.assinaturas to authenticated;
grant select, insert, update on public.progresso   to authenticated;
grant all                    on public.assinaturas to service_role;
grant all                    on public.progresso   to service_role;
