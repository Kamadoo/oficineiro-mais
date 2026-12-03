alter table public.visitas add column if not exists professores_atendidos jsonb
  check (professores_atendidos is null
         or (jsonb_typeof(professores_atendidos) = 'array' and jsonb_array_length(professores_atendidos) between 1 and 30));

create or replace function privado.professores_da_visita(p jsonb)
returns jsonb
language plpgsql immutable set search_path = ''
as $$
declare
  v_lista jsonb := '[]'::jsonb;
  v_vistos text[] := '{}';
  v_item jsonb;
  v_nome text;
  v_desc text;
begin
  if p is null or jsonb_typeof(p) = 'null' then return null; end if;
  if jsonb_typeof(p) <> 'array' then perform privado.invalido('lista de professores inválida'); end if;
  for v_item in select x from jsonb_array_elements(p) with ordinality as e(x, n) order by n loop
    if jsonb_typeof(v_item) <> 'object' then perform privado.invalido('lista de professores inválida'); end if;
    v_nome := nullif(regexp_replace(trim(coalesce(v_item ->> 'nome', '')), '\s+', ' ', 'g'), '');
    v_desc := nullif(trim(coalesce(v_item ->> 'descricao', '')), '');
    if v_nome is null then
      if v_desc is not null then perform privado.invalido('informe o nome do professor atendido'); end if;
      continue;
    end if;
    if length(v_nome) < 2 or length(v_nome) > 120 then perform privado.invalido('nome de professor deve ter de 2 a 120 caracteres'); end if;
    if length(coalesce(v_desc, '')) > 500 then perform privado.invalido('descrição do atendimento com até 500 caracteres'); end if;
    if lower(v_nome) = any(v_vistos) then perform privado.invalido('professor repetido na lista'); end if;
    v_vistos := v_vistos || lower(v_nome);
    v_lista := v_lista || jsonb_build_array(jsonb_strip_nulls(jsonb_build_object('nome', v_nome, 'descricao', v_desc)));
  end loop;
  if jsonb_array_length(v_lista) > 30 then perform privado.invalido('informe no máximo 30 professores por visita'); end if;
  return nullif(v_lista, '[]'::jsonb);
end;
$$;

create or replace function privado.gravar_professores_visita(p_id bigint, p jsonb)
returns void
language plpgsql security definer set search_path = ''
as $$
declare v public.visitas;
begin
  if not (p ? 'professores') then return; end if;
  if not privado.acesso_ok() or privado.papel_atual() is distinct from 'analista' then perform privado.negar(); end if;
  select * into v from public.visitas where id = p_id for update;
  if v.id is null or v.analista_id <> auth.uid() or (v.criado_em <> now() and v.editado_em is distinct from now()) then
    perform privado.invalido('visita não encontrada');
  end if;
  update public.visitas set professores_atendidos = privado.professores_da_visita(p -> 'professores') where id = p_id;
end;
$$;

create or replace function public.registrar_visita(p jsonb)
returns bigint language plpgsql security invoker set search_path = ''
as $$
declare v_id bigint;
begin
  if jsonb_typeof(p) = 'object' and p ? 'professores' then perform privado.professores_da_visita(p -> 'professores'); end if;
  v_id := privado.registrar_visita(p);
  perform privado.gravar_professores_visita(v_id, p);
  return v_id;
end;
$$;

create or replace function public.editar_visita(p_id bigint, p jsonb)
returns void language plpgsql security invoker set search_path = ''
as $$
begin
  if jsonb_typeof(p) = 'object' and p ? 'professores' then perform privado.professores_da_visita(p -> 'professores'); end if;
  perform privado.editar_visita(p_id, p);
  perform privado.gravar_professores_visita(p_id, p);
end;
$$;

revoke all on function privado.professores_da_visita(jsonb), privado.gravar_professores_visita(bigint, jsonb)
  from public, anon, authenticated;
grant execute on function privado.professores_da_visita(jsonb), privado.gravar_professores_visita(bigint, jsonb)
  to authenticated;
revoke all on function public.registrar_visita(jsonb), public.editar_visita(bigint, jsonb) from public, anon;
grant execute on function public.registrar_visita(jsonb), public.editar_visita(bigint, jsonb) to authenticated;
