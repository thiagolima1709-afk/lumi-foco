-- Lumi Foco: aba Admin (só para o dono do app).
-- Rode no Supabase > SQL Editor. Pode rodar de novo sem problema.
--
-- Quem é admin fica na tabela "admins" (pelo id da conta, não pelo e-mail).
-- O app só mostra a aba Admin para quem está nela, e o banco também confere:
-- mesmo que alguém mexa no app, sem estar em "admins" ele não lê nem altera nada.

create table if not exists public.admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
alter table public.admins enable row level security;
revoke all on public.admins from anon, authenticated;
grant all on public.admins to service_role;

-- "Eu sou admin?"
create or replace function public.sou_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.admins where user_id = auth.uid());
$$;
revoke execute on function public.sou_admin() from public, anon;
grant execute on function public.sou_admin() to authenticated;

-- Admin pode ver, criar, alterar e apagar qualquer acesso (assinatura).
drop policy if exists "admin gerencia assinaturas" on public.assinaturas;
create policy "admin gerencia assinaturas" on public.assinaturas
  for all to authenticated
  using (public.sou_admin()) with check (public.sou_admin());
grant select, insert, update, delete on public.assinaturas to authenticated;

-- Lista das contas criadas no app (só admin).
create or replace function public.admin_usuarios()
returns table (id uuid, email text, nome text, criado_em timestamptz, ultimo_login timestamptz)
language plpgsql stable security definer set search_path = public, auth as $$
begin
  if not public.sou_admin() then raise exception 'Acesso negado'; end if;
  return query
    select u.id, u.email::text, (u.raw_user_meta_data->>'name')::text, u.created_at, u.last_sign_in_at
    from auth.users u order by u.created_at desc;
end $$;
revoke execute on function public.admin_usuarios() from public, anon;
grant execute on function public.admin_usuarios() to authenticated;

-- Trocar a senha de um cliente (quando ele esquecer). Só admin.
create or replace function public.admin_trocar_senha(p_email text, p_senha text) returns void
language plpgsql security definer set search_path = public, auth, extensions as $$
begin
  if not public.sou_admin() then raise exception 'Acesso negado'; end if;
  if length(coalesce(p_senha, '')) < 6 then raise exception 'A senha precisa ter pelo menos 6 caracteres'; end if;
  update auth.users
     set encrypted_password = extensions.crypt(p_senha, extensions.gen_salt('bf')), updated_at = now()
   where lower(email) = lower(p_email);
  if not found then raise exception 'Conta não encontrada'; end if;
end $$;
revoke execute on function public.admin_trocar_senha(text, text) from public, anon;
grant execute on function public.admin_trocar_senha(text, text) to authenticated;

-- Apagar a conta de um cliente (some o login e o progresso da criança). Só admin.
create or replace function public.admin_excluir_conta(p_email text) returns void
language plpgsql security definer set search_path = public, auth as $$
begin
  if not public.sou_admin() then raise exception 'Acesso negado'; end if;
  if exists (select 1 from public.admins a join auth.users u on u.id = a.user_id where lower(u.email) = lower(p_email)) then
    raise exception 'Não é possível apagar a conta de um admin';
  end if;
  delete from public.assinaturas where lower(email) = lower(p_email);
  delete from auth.users where lower(email) = lower(p_email);
  if not found then raise exception 'Conta não encontrada'; end if;
end $$;
revoke execute on function public.admin_excluir_conta(text) from public, anon;
grant execute on function public.admin_excluir_conta(text) to authenticated;

-- Trocar o e-mail de login de um cliente. O acesso (assinatura) vai junto. Só admin.
create or replace function public.admin_trocar_email(p_email text, p_novo text) returns void
language plpgsql security definer set search_path = public, auth as $$
declare v_id uuid; v_novo text := lower(trim(coalesce(p_novo, '')));
begin
  if not public.sou_admin() then raise exception 'Acesso negado'; end if;
  if v_novo !~ '^[^@[:space:]]+@[^@[:space:]]+\.[^@[:space:]]+$' then raise exception 'E-mail inválido'; end if;
  if exists (select 1 from auth.users where lower(email) = v_novo) then raise exception 'Já existe uma conta com este e-mail'; end if;
  select id into v_id from auth.users where lower(email) = lower(p_email);
  if v_id is null then raise exception 'Conta não encontrada'; end if;
  update auth.users set email = v_novo, updated_at = now() where id = v_id;
  update auth.identities set identity_data = jsonb_set(identity_data, '{email}', to_jsonb(v_novo)), updated_at = now()
   where user_id = v_id and provider = 'email';
  if not exists (select 1 from public.assinaturas where lower(email) = v_novo) then
    update public.assinaturas set email = v_novo, atualizado_em = now() where lower(email) = lower(p_email);
  end if;
end $$;
revoke execute on function public.admin_trocar_email(text, text) from public, anon;
grant execute on function public.admin_trocar_email(text, text) to authenticated;

-- Por último, torne a SUA conta admin (troque pelo seu e-mail; a conta já precisa existir no app):
-- insert into public.admins (user_id) select id from auth.users where lower(email) = lower('SEU_EMAIL_AQUI')
-- on conflict do nothing;
