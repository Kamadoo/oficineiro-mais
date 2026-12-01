alter table public.escolas add column if not exists comum_aos_analistas boolean not null default false;

update public.escolas
   set comum_aos_analistas = true,
       sigla = 'SEMED',
       nome = case when nome = 'Semed' then 'Secretaria Municipal de Educação' else nome end
 where sigla in ('Sede', 'SEMED');

create or replace function privado.ve_escola(p_escola smallint)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select privado.acesso_ok() and case privado.papel_atual()
    when 'gerente'     then true
    when 'coordenador' then true
    when 'analista'    then exists (select 1 from public.escolas e
                                     where e.id = p_escola
                                       and (e.carteira_id = privado.carteira_atual() or e.comum_aos_analistas))
    when 'direcao'     then p_escola = privado.escola_atual()
    when 'oficineiro'  then p_escola = privado.escola_atual()
    else false
  end;
$$;

create or replace function privado.agendar_visita(
  p_analista uuid, p_escola smallint, p_data date, p_hora time, p_origem text,
  p_tipo text default null, p_foco text default null, p_orientacao text default null
)
returns bigint
language plpgsql security definer set search_path = ''
as $$
declare v_a public.perfis; v_e public.escolas; v_id bigint; v_dia text;
begin
  if not privado.acesso_ok() or privado.papel_atual() not in ('gerente', 'coordenador') then perform privado.negar(); end if;
  select * into v_a from public.perfis where id = p_analista;
  if v_a.id is null or v_a.papel <> 'analista' or not v_a.ativo then perform privado.invalido('escolha um analista ativo'); end if;
  select * into v_e from public.escolas where id = p_escola;
  if v_e.id is null or v_e.ativa is false then perform privado.invalido('escolha uma escola ativa'); end if;
  if v_e.carteira_id is distinct from v_a.carteira_id and not v_e.comum_aos_analistas then
    perform privado.invalido('esta escola não é da carteira deste analista');
  end if;
  if p_data is null or p_data < privado.hoje() or p_data > privado.hoje() + 180 then
    perform privado.invalido('escolha uma data entre hoje e os próximos 6 meses');
  end if;
  v_dia := privado.dia_de_visita(p_data);
  if v_dia is not null then perform privado.invalido(v_dia); end if;
  if coalesce(p_origem, '') not in ('relatorio', 'mapa_calor', 'demanda', 'gerencia') then
    perform privado.invalido('origem da visita inválida');
  end if;
  if exists (select 1 from public.visitas_agenda
              where analista_id = p_analista and escola_id = p_escola and data = p_data and status = 'agendada') then
    perform privado.invalido('este analista já tem visita agendada nesta escola neste dia');
  end if;
  insert into public.visitas_agenda (analista_id, escola_id, data, hora, origem, tipo, foco, orientacao, criada_por)
  values (p_analista, p_escola, p_data, p_hora, p_origem,
          nullif(left(trim(coalesce(p_tipo, '')), 80), ''),
          nullif(left(trim(coalesce(p_foco, '')), 120), ''),
          nullif(left(trim(coalesce(p_orientacao, '')), 1000), ''),
          auth.uid())
  returning id into v_id;
  return v_id;
end;
$$;
