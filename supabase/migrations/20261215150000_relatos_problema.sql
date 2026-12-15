create table if not exists public.relatos_problema (
  id            bigint generated always as identity primary key,
  criado_em     timestamptz not null default now(),
  autor_id      uuid references public.perfis (id) on delete set null,
  autor_nome    text not null check (length(autor_nome) between 1 and 120),
  papel         text not null check (length(papel) between 1 and 40),
  tela          text check (length(tela) <= 200),
  descricao     text not null check (length(descricao) between 10 and 2000),
  navegador     text check (length(navegador) <= 200),
  versao        text check (length(versao) <= 20),
  estado        text not null default 'enviando'
                check (estado in ('enviando', 'novo', 'em_analise', 'resolvido', 'descartado')),
  nota          text check (length(nota) <= 1000),
  atualizado_em timestamptz,
  atualizado_nome text check (length(atualizado_nome) between 1 and 120)
);
create index if not exists relatos_problema_criado on public.relatos_problema (criado_em desc);
create index if not exists relatos_problema_autor on public.relatos_problema (autor_id, criado_em desc);

create table if not exists public.relatos_problema_anexos (
  id         bigint generated always as identity primary key,
  relato_id  bigint not null references public.relatos_problema (id) on delete cascade,
  ordem      smallint not null check (ordem between 1 and 3),
  caminho    text not null unique check (length(caminho) between 10 and 200),
  nome       text not null check (length(nome) between 1 and 200),
  tipo       text not null check (tipo in ('image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif',
                                           'video/mp4', 'video/quicktime', 'video/webm')),
  tamanho    integer not null check (tamanho between 1 and 52428800),
  apagado_em timestamptz,
  unique (relato_id, ordem)
);

alter table public.relatos_problema enable row level security;
alter table public.relatos_problema_anexos enable row level security;
revoke all on table public.relatos_problema, public.relatos_problema_anexos from public, anon, authenticated;
grant select (id, criado_em, autor_nome, papel, tela, descricao, navegador, versao, estado, nota, atualizado_em,
              atualizado_nome)
  on table public.relatos_problema to authenticated;
grant select (id, relato_id, ordem, caminho, nome, tipo, tamanho, apagado_em)
  on table public.relatos_problema_anexos to authenticated;

drop policy if exists relatos_problema_ler on public.relatos_problema;
create policy relatos_problema_ler on public.relatos_problema for select to authenticated
  using ((select privado.eh_admin()) and estado <> 'enviando');
drop policy if exists relatos_problema_anexos_ler on public.relatos_problema_anexos;
create policy relatos_problema_anexos_ler on public.relatos_problema_anexos for select to authenticated
  using ((select privado.eh_admin()));

create or replace function privado.dias_dos_anexos()
returns integer
language sql immutable set search_path = ''
as $$ select 90 $$;

create or replace function privado.texto_limpo(p_texto text, p_limite integer)
returns text
language sql immutable set search_path = ''
as $$ select nullif(btrim(left(regexp_replace(coalesce(p_texto, ''), '[[:cntrl:]]+', ' ', 'g'), p_limite)), '') $$;

create or replace function privado.criar_relato_problema(
  p_descricao text, p_tela text, p_navegador text, p_versao text, p_anexos jsonb
)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_papel public.papel := privado.papel_atual();
  v_descricao text := nullif(btrim(left(regexp_replace(replace(coalesce(p_descricao, ''), E'\r\n', E'\n'), '[\x01-\x09\x0b-\x1f\x7f]+', ' ', 'g'), 2001)), '');
  v_id bigint;
  v_anexo record;
  v_ext text;
  v_caminhos jsonb := '[]'::jsonb;
begin
  if v_uid is null or v_papel is null or not privado.acesso_ok() then perform privado.negar(); end if;
  if v_descricao is null or length(v_descricao) < 10 then
    perform privado.invalido('descreva o problema com pelo menos 10 caracteres');
  end if;
  if length(v_descricao) > 2000 then perform privado.invalido('descrição com mais de 2000 caracteres'); end if;
  if jsonb_typeof(p_anexos) is distinct from 'array' or jsonb_array_length(p_anexos) not between 1 and 3 then
    perform privado.invalido('anexe de 1 a 3 fotos ou vídeos');
  end if;
  if (select count(*) from public.relatos_problema
       where autor_id = v_uid and criado_em > now() - interval '1 day') >= 10 then
    perform privado.invalido('limite de 10 relatos por dia atingido');
  end if;

  insert into public.relatos_problema (autor_id, autor_nome, papel, tela, descricao, navegador, versao)
  values (v_uid, coalesce((select p.nome from public.perfis p where p.id = v_uid), 'Usuário'), v_papel::text,
          privado.texto_limpo(p_tela, 200), v_descricao, privado.texto_limpo(p_navegador, 200),
          privado.texto_limpo(p_versao, 20))
  returning id into v_id;

  for v_anexo in
    select a.ordem::smallint as ordem, privado.texto_limpo(a.nome, 200) as nome, lower(a.tipo) as tipo, a.tamanho
      from rows from (jsonb_to_recordset(p_anexos) as (nome text, tipo text, tamanho bigint)) with ordinality
           as a(nome, tipo, tamanho, ordem)
  loop
    v_ext := case v_anexo.tipo
               when 'image/jpeg' then 'jpg' when 'image/png' then 'png' when 'image/webp' then 'webp'
               when 'image/heic' then 'heic' when 'image/heif' then 'heif' when 'video/mp4' then 'mp4'
               when 'video/quicktime' then 'mov' when 'video/webm' then 'webm' end;
    if v_ext is null then perform privado.invalido('anexo ' || v_anexo.ordem || ': envie foto (JPG, PNG, WEBP) ou vídeo (MP4, MOV, WEBM)'); end if;
    if v_anexo.tamanho is null or v_anexo.tamanho not between 1 and 52428800 then
      perform privado.invalido('anexo ' || v_anexo.ordem || ': o arquivo deve ter até 50 MB');
    end if;
    insert into public.relatos_problema_anexos (relato_id, ordem, caminho, nome, tipo, tamanho)
    values (v_id, v_anexo.ordem, v_uid::text || '/' || v_id || '/' || v_anexo.ordem || '.' || v_ext,
            coalesce(v_anexo.nome, 'anexo ' || v_anexo.ordem), v_anexo.tipo, v_anexo.tamanho::integer);
    v_caminhos := v_caminhos || to_jsonb(v_uid::text || '/' || v_id || '/' || v_anexo.ordem || '.' || v_ext);
  end loop;

  return jsonb_build_object('id', v_id, 'caminhos', v_caminhos);
end;
$$;

create or replace function privado.pode_enviar_anexo(p_caminho text)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.relatos_problema_anexos a
                   join public.relatos_problema r on r.id = a.relato_id
                  where a.caminho = p_caminho and r.autor_id = auth.uid() and r.estado = 'enviando'
                    and r.criado_em > now() - interval '1 hour')
$$;

create or replace function privado.confirmar_relato_problema(p_id bigint)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_faltam integer := 0;
begin
  if auth.uid() is null or not privado.acesso_ok() then perform privado.negar(); end if;
  if not exists (select 1 from public.relatos_problema
                  where id = p_id and autor_id = auth.uid() and estado = 'enviando') then
    perform privado.invalido('relato não encontrado');
  end if;
  if to_regclass('storage.objects') is not null then
    execute 'select count(*) from public.relatos_problema_anexos a
              where a.relato_id = $1
                and not exists (select 1 from storage.objects o where o.bucket_id = ''relatos-problema'' and o.name = a.caminho)'
      into v_faltam using p_id;
  end if;
  if v_faltam > 0 then perform privado.invalido('os anexos não terminaram de enviar; tente de novo'); end if;
  update public.relatos_problema set estado = 'novo' where id = p_id;
  perform auditoria.registrar('RELATO_PROBLEMA', 'relatos_problema', p_id::text, null);
end;
$$;

create or replace function privado.mudar_relato_problema(p_id bigint, p_estado text, p_nota text)
returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not privado.eh_admin() then perform privado.negar(); end if;
  if p_estado is null or p_estado not in ('novo', 'em_analise', 'resolvido', 'descartado') then
    perform privado.invalido('situação inválida');
  end if;
  update public.relatos_problema
     set estado = p_estado, nota = privado.texto_limpo(p_nota, 1000), atualizado_em = now(),
         atualizado_nome = coalesce((select p.nome from public.perfis p where p.id = auth.uid()), 'Administrador')
   where id = p_id and estado <> 'enviando';
  if not found then perform privado.invalido('relato não encontrado'); end if;
  perform auditoria.registrar('RELATO_PROBLEMA_SITUACAO', 'relatos_problema', p_id::text, jsonb_build_object('estado', p_estado));
end;
$$;

create or replace function privado.anexos_vencidos()
returns table (id bigint, caminho text)
language plpgsql security definer set search_path = ''
as $$
begin
  if not privado.eh_admin() then perform privado.negar(); end if;
  return query
    select a.id, a.caminho
      from public.relatos_problema_anexos a
      join public.relatos_problema r on r.id = a.relato_id
     where a.apagado_em is null
       and (r.criado_em < now() - make_interval(days => privado.dias_dos_anexos())
            or (r.estado = 'enviando' and r.criado_em < now() - interval '1 day'))
     order by a.id
     limit 500;
end;
$$;

create or replace function privado.marcar_anexos_apagados(p_ids bigint[])
returns integer
language plpgsql security definer set search_path = ''
as $$
declare
  v_n integer;
begin
  if not privado.eh_admin() then perform privado.negar(); end if;
  if p_ids is null or cardinality(p_ids) not between 1 and 500 then perform privado.invalido('envie de 1 a 500 anexos'); end if;
  update public.relatos_problema_anexos a
     set apagado_em = now()
    from public.relatos_problema r
   where a.id = any (p_ids) and a.apagado_em is null and r.id = a.relato_id
     and (r.criado_em < now() - make_interval(days => privado.dias_dos_anexos())
          or (r.estado = 'enviando' and r.criado_em < now() - interval '1 day'));
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;

create or replace function public.criar_relato_problema(
  p_descricao text, p_tela text, p_navegador text, p_versao text, p_anexos jsonb
)
returns jsonb
language sql security invoker set search_path = ''
as $$ select privado.criar_relato_problema(p_descricao, p_tela, p_navegador, p_versao, p_anexos) $$;

create or replace function public.confirmar_relato_problema(p_id bigint)
returns void
language sql security invoker set search_path = ''
as $$ select privado.confirmar_relato_problema(p_id) $$;

create or replace function public.mudar_relato_problema(p_id bigint, p_estado text, p_nota text default null)
returns void
language sql security invoker set search_path = ''
as $$ select privado.mudar_relato_problema(p_id, p_estado, p_nota) $$;

create or replace function public.anexos_vencidos()
returns table (id bigint, caminho text)
language sql security invoker set search_path = ''
as $$ select v.id, v.caminho from privado.anexos_vencidos() v $$;

create or replace function public.marcar_anexos_apagados(p_ids bigint[])
returns integer
language sql security invoker set search_path = ''
as $$ select privado.marcar_anexos_apagados(p_ids) $$;

revoke all on function privado.dias_dos_anexos(),
                       privado.texto_limpo(text, integer),
                       privado.criar_relato_problema(text, text, text, text, jsonb),
                       privado.pode_enviar_anexo(text),
                       privado.confirmar_relato_problema(bigint),
                       privado.mudar_relato_problema(bigint, text, text),
                       privado.anexos_vencidos(),
                       privado.marcar_anexos_apagados(bigint[]),
                       public.criar_relato_problema(text, text, text, text, jsonb),
                       public.confirmar_relato_problema(bigint),
                       public.mudar_relato_problema(bigint, text, text),
                       public.anexos_vencidos(),
                       public.marcar_anexos_apagados(bigint[])
  from public, anon, authenticated;
grant execute on function privado.criar_relato_problema(text, text, text, text, jsonb),
                          privado.pode_enviar_anexo(text),
                          privado.confirmar_relato_problema(bigint),
                          privado.mudar_relato_problema(bigint, text, text),
                          privado.anexos_vencidos(),
                          privado.marcar_anexos_apagados(bigint[]),
                          public.criar_relato_problema(text, text, text, text, jsonb),
                          public.confirmar_relato_problema(bigint),
                          public.mudar_relato_problema(bigint, text, text),
                          public.anexos_vencidos(),
                          public.marcar_anexos_apagados(bigint[])
  to authenticated;

do $$
begin
  if to_regclass('storage.buckets') is null or to_regclass('storage.objects') is null then
    return;
  end if;
  insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
  values ('relatos-problema', 'relatos-problema', false, 52428800,
          array['image/jpeg', 'image/png', 'image/webp', 'image/heic', 'image/heif', 'video/mp4', 'video/quicktime', 'video/webm'])
  on conflict (id) do update
    set public = false, file_size_limit = excluded.file_size_limit, allowed_mime_types = excluded.allowed_mime_types;

  execute 'drop policy if exists relatos_problema_enviar on storage.objects';
  execute 'create policy relatos_problema_enviar on storage.objects for insert to authenticated
             with check (bucket_id = ''relatos-problema'' and (select privado.pode_enviar_anexo(name)))';
  execute 'drop policy if exists relatos_problema_ver on storage.objects';
  execute 'create policy relatos_problema_ver on storage.objects for select to authenticated
             using (bucket_id = ''relatos-problema''
                    and ((select privado.eh_admin()) or (select privado.pode_enviar_anexo(name))))';
  execute 'drop policy if exists relatos_problema_apagar on storage.objects';
  execute 'create policy relatos_problema_apagar on storage.objects for delete to authenticated
             using (bucket_id = ''relatos-problema'' and (select privado.eh_admin()))';
end;
$$;
