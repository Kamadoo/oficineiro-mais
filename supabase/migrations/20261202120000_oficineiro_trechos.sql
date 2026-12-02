alter table public.perfis drop constraint if exists escopo_por_papel;
alter table public.perfis add constraint escopo_por_papel check (
  (papel::text in ('oficineiro', 'direcao') and escola_id is not null and carteira_id is null) or
  (papel::text = 'oficineiro' and cargo = 'tempo_integral' and escola_id is null and carteira_id is null) or
  (papel::text = 'analista' and carteira_id is not null and escola_id is null) or
  (papel::text in ('gerente', 'coordenador', 'administrador') and escola_id is null and carteira_id is null)
);

alter table public.presenca_tentativas drop constraint if exists presenca_tentativas_tipo_check;
alter table public.presenca_tentativas add constraint presenca_tentativas_tipo_check
  check (tipo in ('entrada', 'saida_almoco', 'retorno_almoco', 'saida', 'chegada'));

create table if not exists public.presenca_trechos (
  id                   bigint generated always as identity primary key,
  presenca_id          bigint not null references public.presencas(id) on delete cascade,
  oficineiro_id        uuid not null references public.perfis(id),
  escola_id            smallint not null references public.escolas(id),
  chegada              timestamptz not null,
  saida                timestamptz,
  distancia_chegada_m  integer check (distancia_chegada_m >= 0),
  distancia_saida_m    integer check (distancia_saida_m >= 0),
  precisao_chegada_m   integer check (precisao_chegada_m between 0 and 100000),
  precisao_saida_m     integer check (precisao_saida_m between 0 and 100000),
  chegada_sem_internet boolean not null default false,
  saida_sem_internet   boolean not null default false,
  atraso_chegada_s     integer check (atraso_chegada_s >= 0),
  atraso_saida_s       integer check (atraso_saida_s >= 0),
  ajustado             boolean not null default false,
  check (saida is null or saida > chegada)
);
create index if not exists presenca_trechos_presenca_idx on public.presenca_trechos (presenca_id, chegada);
create index if not exists presenca_trechos_escola_idx on public.presenca_trechos (escola_id, chegada);
create index if not exists presenca_trechos_oficineiro_idx on public.presenca_trechos (oficineiro_id, chegada);
create unique index if not exists presenca_trechos_aberto_uidx on public.presenca_trechos (presenca_id) where saida is null;
alter table public.presenca_trechos enable row level security;
revoke all on public.presenca_trechos from anon, authenticated;
grant select on public.presenca_trechos to authenticated;
drop policy if exists presenca_trechos_ler on public.presenca_trechos;
create policy presenca_trechos_ler on public.presenca_trechos for select to authenticated
  using ((oficineiro_id = (select auth.uid()) and (select privado.acesso_ok()))
         or ((select privado.papel_atual()) in ('direcao', 'analista', 'coordenador', 'gerente') and privado.ve_escola(escola_id)));
drop trigger if exists auditoria on public.presenca_trechos;
create trigger auditoria after insert or update or delete on public.presenca_trechos
  for each row execute function auditoria.trigger_linha();

alter table public.presenca_ajustes add column if not exists integral boolean not null default false;
alter table public.presenca_ajustes add column if not exists trecho_id bigint references public.presenca_trechos(id) on delete set null;

create or replace function privado.eh_integral(p_usuario uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select coalesce((select p.papel::text = 'oficineiro' and p.cargo = 'tempo_integral' from public.perfis p where p.id = p_usuario), false)
$$;

create or replace function privado.ve_trechos_da_presenca(p_presenca bigint)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.presenca_trechos t where t.presenca_id = p_presenca and privado.ve_escola(t.escola_id))
$$;

create or replace function privado.ve_oficineiro_por_trecho(p_oficineiro uuid)
returns boolean
language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.presenca_trechos t where t.oficineiro_id = p_oficineiro and privado.ve_escola(t.escola_id))
$$;

revoke all on function privado.eh_integral(uuid), privado.ve_trechos_da_presenca(bigint), privado.ve_oficineiro_por_trecho(uuid)
  from public, anon;
grant execute on function privado.eh_integral(uuid), privado.ve_trechos_da_presenca(bigint), privado.ve_oficineiro_por_trecho(uuid)
  to authenticated;

drop policy if exists presencas_ler on public.presencas;
create policy presencas_ler on public.presencas for select to authenticated
  using ((privado.ve_escola(escola_id) and ((select privado.papel_atual()) <> 'oficineiro' or oficineiro_id = (select auth.uid())))
         or (oficineiro_id = (select auth.uid()) and (select privado.acesso_ok()) and (select privado.eh_integral(auth.uid())))
         or ((select privado.papel_atual()) in ('direcao', 'analista') and privado.ve_trechos_da_presenca(id)));

drop policy if exists perfis_ler on public.perfis;
create policy perfis_ler on public.perfis for select to authenticated
  using (
    (id = (select auth.uid()) and (select privado.mfa_ok()))
    or (select privado.ve_tudo())
    or (escola_id is not null and privado.ve_escola(escola_id))
    or (papel = 'oficineiro' and (select privado.papel_atual()) in ('direcao', 'analista') and privado.ve_oficineiro_por_trecho(id))
  );

create or replace function privado.trabalhado_dia(p public.presencas, p_agora timestamptz default null)
returns integer
language sql stable set search_path = ''
as $$
  select case
           when p.id is not null and exists (select 1 from public.presenca_trechos t where t.presenca_id = p.id) then
             (select coalesce(sum(greatest(0, extract(epoch from (coalesce(t.saida, p_agora, t.chegada) - t.chegada)) / 60)::integer), 0)::integer
                from public.presenca_trechos t where t.presenca_id = p.id)
           when p.inicio is null then 0
           when p.pausa_inicio is null then
             greatest(0, extract(epoch from (coalesce(p.fim, p_agora, p.inicio) - p.inicio)) / 60)::integer
           else
             greatest(0, extract(epoch from (p.pausa_inicio - p.inicio)) / 60)::integer
             + case when p.pausa_fim is null then 0
                    else greatest(0, extract(epoch from (coalesce(p.fim, p_agora, p.pausa_fim) - p.pausa_fim)) / 60)::integer end
         end
$$;

create or replace function privado.recompor_dia_integral(p_presenca bigint)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_primeiro public.presenca_trechos;
  v_ultimo public.presenca_trechos;
  v_aberto boolean;
begin
  select * into v_primeiro from public.presenca_trechos where presenca_id = p_presenca order by chegada, id limit 1;
  if v_primeiro.id is null then return; end if;
  select * into v_ultimo from public.presenca_trechos where presenca_id = p_presenca order by chegada desc, id desc limit 1;
  v_aberto := exists (select 1 from public.presenca_trechos where presenca_id = p_presenca and saida is null);
  update public.presencas
     set escola_id = v_primeiro.escola_id, inicio = v_primeiro.chegada, distancia_inicio_m = v_primeiro.distancia_chegada_m,
         fim = case when v_aberto then null else v_ultimo.saida end,
         distancia_fim_m = case when v_aberto then null else v_ultimo.distancia_saida_m end,
         pausa_inicio = null, pausa_fim = null
   where id = p_presenca;
  perform privado.calcular_dia(p_presenca);
end;
$$;

create or replace function privado.conferir_trecho(p_presenca bigint, p_trecho bigint, p_chegada timestamptz, p_saida timestamptz)
returns void
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_total integer;
begin
  if p_chegada is null or p_saida is null then perform privado.invalido('informe a chegada e a saída do trecho'); end if;
  if p_saida <= p_chegada then perform privado.invalido('a saída precisa ser depois da chegada'); end if;
  if p_presenca is null then
    v_total := 0;
  else
    if exists (select 1 from public.presenca_trechos t
                where t.presenca_id = p_presenca and t.id is distinct from p_trecho
                  and tstzrange(t.chegada, coalesce(t.saida, 'infinity'::timestamptz)) && tstzrange(p_chegada, p_saida)) then
      perform privado.invalido('este horário se sobrepõe a outro trecho do mesmo dia');
    end if;
    select coalesce(sum(greatest(0, extract(epoch from (t.saida - t.chegada)) / 60)::integer), 0)::integer into v_total
      from public.presenca_trechos t
     where t.presenca_id = p_presenca and t.id is distinct from p_trecho and t.saida is not null;
  end if;
  if v_total + greatest(0, extract(epoch from (p_saida - p_chegada)) / 60)::integer > privado.limite_dia() then
    perform privado.invalido('com estes horários o dia passa de 8 horas trabalhadas');
  end if;
end;
$$;

revoke all on function privado.recompor_dia_integral(bigint), privado.conferir_trecho(bigint, bigint, timestamptz, timestamptz)
  from public, anon, authenticated;

create or replace function privado.escolas_proximas(p_lat double precision, p_lng double precision, p_precisao integer default null)
returns table(escola_id smallint, sigla text, nome text, distancia_m integer, raio_m smallint, dentro boolean)
language plpgsql stable security definer set search_path = ''
as $$
begin
  if privado.papel_atual() is distinct from 'oficineiro' or not privado.acesso_ok() or not privado.eh_integral(auth.uid()) then
    perform privado.negar();
  end if;
  if p_lat is null or p_lng is null or p_lat not between -90 and 90 or p_lng not between -180 and 180 then
    perform privado.invalido('localização inválida');
  end if;
  return query
  select x.id, x.sigla, x.nome, x.dist, x.raio_m, x.dist <= x.raio_m
    from (select e.id, e.sigla, e.nome, e.raio_m,
                 privado.distancia_m(p_lat, p_lng, e.latitude, e.longitude)::integer as dist
            from public.escolas e
           where e.ativa and e.latitude is not null and e.longitude is not null and not e.comum_aos_analistas) x
   order by x.dist, x.nome
   limit 5;
end;
$$;

create or replace function privado.marcar_trecho(
  p_tipo text, p_escola smallint, p_lat double precision, p_lng double precision,
  p_precisao integer default null, p_quando timestamptz default null
)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_esc public.escolas;
  v_p public.presencas;
  v_t public.presenca_trechos;
  v_dist integer;
  v_prec integer := case when p_precisao between 0 and 100000 then p_precisao end;
  v_motivo text;
  v_agora timestamptz := clock_timestamp();
  v_quando timestamptz := clock_timestamp();
  v_atraso integer;
  v_data date;
begin
  if privado.papel_atual() is distinct from 'oficineiro' or not privado.acesso_ok() or not privado.eh_integral(v_uid) then
    perform privado.negar();
  end if;
  if p_tipo is null or p_tipo not in ('chegada', 'saida') then perform privado.invalido('marcação inválida'); end if;
  if (p_lat is null) <> (p_lng is null) or p_lat not between -90 and 90 or p_lng not between -180 and 180 then
    perform privado.invalido('localização inválida');
  end if;
  if p_quando is not null then
    if p_quando > v_agora + interval '2 minutes' then
      perform privado.invalido('a hora da marcação está no futuro; confira o relógio do aparelho');
    end if;
    if p_quando < v_agora - interval '8 hours' then
      perform privado.invalido('marcação feita sem internet há mais de 8 horas; peça o ajuste pelo espelho de presença');
    end if;
    v_quando := least(p_quando, v_agora);
    v_atraso := greatest(0, round(extract(epoch from v_agora - v_quando))::integer);
  end if;
  v_data := (v_quando at time zone 'America/Sao_Paulo')::date;

  select t.* into v_t from public.presenca_trechos t
   where t.oficineiro_id = v_uid and t.saida is null and t.chegada > v_quando - interval '16 hours'
   order by t.chegada desc limit 1
   for update;

  if p_tipo = 'chegada' then
    if v_t.id is not null then
      perform privado.invalido('registre a saída da escola anterior antes de uma nova chegada');
    end if;
    select * into v_esc from public.escolas where id = p_escola and ativa and not comum_aos_analistas;
    if v_esc.id is null then perform privado.invalido('escolha a escola em que você chegou'); end if;
    select * into v_p from public.presencas where oficineiro_id = v_uid and data = v_data for update;
    if v_p.id is not null and not exists (select 1 from public.presenca_trechos where presenca_id = v_p.id) then
      perform privado.invalido('a presença de hoje foi registrada de outra forma; peça o ajuste pelo espelho de presença');
    end if;
    if v_p.id is not null and exists (select 1 from public.presenca_trechos where presenca_id = v_p.id and saida >= v_quando) then
      perform privado.invalido('a marcação precisa ser posterior à anterior');
    end if;
  else
    if v_t.id is null then perform privado.invalido('não há chegada aberta para registrar a saída'); end if;
    if p_escola is not null and p_escola <> v_t.escola_id then
      perform privado.invalido('a saída precisa ser da mesma escola da chegada');
    end if;
    if v_quando <= v_t.chegada then perform privado.invalido('a marcação precisa ser posterior à anterior'); end if;
    select * into v_esc from public.escolas where id = v_t.escola_id;
  end if;

  if p_lat is null then
    v_motivo := 'Sem localização';
  elsif v_esc.latitude is null or v_esc.longitude is null then
    v_motivo := 'Escola sem localização cadastrada';
  else
    v_dist := privado.distancia_m(p_lat, p_lng, v_esc.latitude, v_esc.longitude);
    if v_prec is not null and v_prec > greatest(v_esc.raio_m, 100) then
      v_motivo := 'Localização imprecisa';
    elsif v_dist > v_esc.raio_m then
      v_motivo := 'Fora do raio da escola';
    end if;
  end if;

  if v_motivo is not null then
    insert into public.presenca_tentativas (oficineiro_id, escola_id, tipo, precisao_m, distancia_m, motivo)
    values (v_uid, v_esc.id, p_tipo, v_prec, v_dist, v_motivo);
    return jsonb_build_object('aceita', false, 'motivo', v_motivo, 'distancia_m', v_dist, 'precisao_m', v_prec,
                              'raio_m', v_esc.raio_m, 'escola', v_esc.nome);
  end if;

  if p_tipo = 'chegada' then
    if v_p.id is null then
      insert into public.presencas (oficineiro_id, escola_id, data, inicio, distancia_inicio_m, horario_status, ponto)
      values (v_uid, v_esc.id, v_data, v_quando, v_dist, 'dentro', true)
      returning * into v_p;
    end if;
    insert into public.presenca_trechos (presenca_id, oficineiro_id, escola_id, chegada, distancia_chegada_m, precisao_chegada_m,
                                         chegada_sem_internet, atraso_chegada_s)
    values (v_p.id, v_uid, v_esc.id, v_quando, v_dist, v_prec, p_quando is not null, v_atraso)
    returning * into v_t;
  else
    update public.presenca_trechos
       set saida = v_quando, distancia_saida_m = v_dist, precisao_saida_m = v_prec,
           saida_sem_internet = p_quando is not null, atraso_saida_s = v_atraso
     where id = v_t.id
    returning * into v_t;
  end if;
  perform privado.recompor_dia_integral(v_t.presenca_id);

  return jsonb_build_object('aceita', true, 'tipo', p_tipo, 'em', v_quando, 'distancia_m', v_dist,
                            'escola', v_esc.nome, 'sem_internet', p_quando is not null);
end;
$$;

create or replace function privado.meu_dia_integral()
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_agora timestamptz := now();
  v_aberto public.presenca_trechos;
  v_p public.presencas;
begin
  if privado.papel_atual() is distinct from 'oficineiro' or not privado.acesso_ok() or not privado.eh_integral(v_uid) then
    perform privado.negar();
  end if;
  select t.* into v_aberto from public.presenca_trechos t
   where t.oficineiro_id = v_uid and t.saida is null and t.chegada > v_agora - interval '16 hours'
   order by t.chegada desc limit 1;
  if v_aberto.id is not null then
    select * into v_p from public.presencas where id = v_aberto.presenca_id;
  else
    select * into v_p from public.presencas where oficineiro_id = v_uid and data = (v_agora at time zone 'America/Sao_Paulo')::date;
  end if;
  return jsonb_build_object(
    'agora', v_agora,
    'data', coalesce(v_p.data, (v_agora at time zone 'America/Sao_Paulo')::date),
    'limite_min', privado.limite_dia(),
    'trabalhado_min', case when v_p.id is null then 0 else privado.trabalhado_dia(v_p, v_agora) end,
    'proxima', case when v_aberto.id is null then 'chegada' else 'saida' end,
    'outra_forma', v_p.id is not null and not exists (select 1 from public.presenca_trechos where presenca_id = v_p.id),
    'aberto', case when v_aberto.id is null then null else jsonb_build_object(
                'id', v_aberto.id, 'escola_id', v_aberto.escola_id, 'chegada', v_aberto.chegada,
                'escola', (select e.nome from public.escolas e where e.id = v_aberto.escola_id),
                'latitude', (select e.latitude from public.escolas e where e.id = v_aberto.escola_id),
                'longitude', (select e.longitude from public.escolas e where e.id = v_aberto.escola_id),
                'raio_m', (select e.raio_m from public.escolas e where e.id = v_aberto.escola_id)) end,
    'trechos', coalesce((select jsonb_agg(jsonb_build_object(
                  'id', t.id, 'escola_id', t.escola_id, 'escola', e.nome, 'sigla', e.sigla, 'chegada', t.chegada, 'saida', t.saida,
                  'minutos', greatest(0, extract(epoch from (coalesce(t.saida, v_agora) - t.chegada)) / 60)::integer,
                  'sem_internet', t.chegada_sem_internet or t.saida_sem_internet) order by t.chegada)
                  from public.presenca_trechos t join public.escolas e on e.id = t.escola_id
                 where t.presenca_id = v_p.id), '[]'::jsonb));
end;
$$;

create or replace function privado.solicitar_ajuste_trecho(
  p_tipo text, p_data date, p_escola smallint, p_trecho bigint, p_chegada time, p_saida time, p_motivo text
)
returns bigint
language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_t text := privado.ciclo_tipo(auth.uid());
  v_p public.presencas;
  v_tr public.presenca_trechos;
  v_esc smallint := p_escola;
  v_id bigint;
begin
  if privado.papel_atual() is distinct from 'oficineiro' or not privado.acesso_ok() or not privado.eh_integral(v_uid) then
    perform privado.negar();
  end if;
  if p_tipo is null or p_tipo not in ('falta', 'esquecimento', 'fora_raio', 'externa') then
    perform privado.invalido('tipo de solicitação inválido');
  end if;
  if p_data is null or p_data > privado.hoje() then perform privado.invalido('escolha uma data até hoje'); end if;
  if p_data < privado.ciclo_inicio(privado.ciclo_de(privado.hoje(), v_t), v_t) then
    perform privado.invalido('o prazo para justificar este dia terminou no fechamento do ciclo');
  end if;
  if length(trim(coalesce(p_motivo, ''))) < 5 then perform privado.invalido('explique o motivo da solicitação'); end if;
  select * into v_p from public.presencas where oficineiro_id = v_uid and data = p_data;
  if p_trecho is not null then
    select * into v_tr from public.presenca_trechos where id = p_trecho and oficineiro_id = v_uid and presenca_id = v_p.id;
    if v_tr.id is null then perform privado.invalido('trecho não encontrado'); end if;
    v_esc := coalesce(v_esc, v_tr.escola_id);
  end if;
  if v_esc is null or not exists (select 1 from public.escolas where id = v_esc and ativa and not comum_aos_analistas) then
    perform privado.invalido('escolha a escola do trecho');
  end if;
  if p_tipo <> 'falta' then
    if v_p.id is not null and not exists (select 1 from public.presenca_trechos where presenca_id = v_p.id) then
      perform privado.invalido('a presença deste dia foi registrada de outra forma; procure a coordenação');
    end if;
    perform privado.conferir_trecho(v_p.id, v_tr.id, (p_data + p_chegada) at time zone 'America/Sao_Paulo',
                                    (p_data + p_saida) at time zone 'America/Sao_Paulo');
  end if;
  if exists (select 1 from public.presenca_ajustes where oficineiro_id = v_uid and data = p_data and status = 'em_analise') then
    perform privado.invalido('já existe uma solicitação em análise para este dia');
  end if;
  insert into public.presenca_ajustes (oficineiro_id, escola_id, data, tipo, entrada, saida, motivo, integral, trecho_id)
  values (v_uid, v_esc, p_data, p_tipo, case when p_tipo <> 'falta' then p_chegada end,
          case when p_tipo <> 'falta' then p_saida end, left(trim(p_motivo), 1000), true,
          case when p_tipo <> 'falta' then v_tr.id end)
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function privado.solicitar_ajuste(p_tipo text, p_data date, p_entrada time, p_saida_almoco time,
                                                    p_retorno_almoco time, p_saida time, p_motivo text)
returns bigint
language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_t text := privado.ciclo_tipo(auth.uid());
  v_p public.presencas;
  v_id bigint;
begin
  if privado.papel_atual() is distinct from 'oficineiro' or not privado.acesso_ok() then perform privado.negar(); end if;
  if privado.eh_integral(v_uid) then perform privado.invalido('informe a escola e os horários do trecho'); end if;
  if p_tipo not in ('falta', 'esquecimento', 'fora_raio', 'almoco', 'externa') then perform privado.invalido('tipo de solicitação inválido'); end if;
  if p_data is null or p_data > privado.hoje() then perform privado.invalido('escolha uma data até hoje'); end if;
  if p_data < privado.ciclo_inicio(privado.ciclo_de(privado.hoje(), v_t), v_t) then
    perform privado.invalido('o prazo para justificar este dia terminou no fechamento do ciclo');
  end if;
  if length(trim(coalesce(p_motivo, ''))) < 5 then perform privado.invalido('explique o motivo da solicitação'); end if;
  if p_tipo <> 'falta' then
    select * into v_p from public.presencas where oficineiro_id = v_uid and data = p_data;
    perform privado.horarios_ajustados(v_p, p_data, p_entrada, p_saida_almoco, p_retorno_almoco, p_saida);
  end if;
  if exists (select 1 from public.presenca_ajustes where oficineiro_id = v_uid and data = p_data and status = 'em_analise') then
    perform privado.invalido('já existe uma solicitação em análise para este dia');
  end if;
  insert into public.presenca_ajustes (oficineiro_id, escola_id, data, tipo, entrada, saida_almoco, retorno_almoco, saida, motivo)
  values (v_uid, coalesce(v_p.escola_id, privado.escola_atual()), p_data, p_tipo,
          case when p_tipo <> 'falta' then p_entrada end, case when p_tipo <> 'falta' then p_saida_almoco end,
          case when p_tipo <> 'falta' then p_retorno_almoco end, case when p_tipo <> 'falta' then p_saida end,
          left(trim(p_motivo), 1000))
  returning id into v_id;
  return v_id;
end;
$$;

create or replace function privado.marcar_presenca(
  p_tipo text, p_lat double precision, p_lng double precision, p_precisao integer default null, p_quando timestamptz default null
)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_esc public.escolas;
  v_p public.presencas;
  v_prox text;
  v_dist integer;
  v_prec integer := case when p_precisao between 0 and 100000 then p_precisao end;
  v_motivo text;
  v_agora timestamptz := clock_timestamp();
  v_quando timestamptz := coalesce(p_quando, clock_timestamp());
  v_atraso integer;
begin
  if privado.papel_atual() is distinct from 'oficineiro' or not privado.acesso_ok() then perform privado.negar(); end if;
  if privado.eh_integral(v_uid) then perform privado.invalido('registre a chegada e a saída de cada escola'); end if;
  if p_tipo not in ('entrada', 'saida_almoco', 'retorno_almoco', 'saida') then perform privado.invalido('marcação inválida'); end if;
  if (p_lat is null) <> (p_lng is null) or p_lat not between -90 and 90 or p_lng not between -180 and 180 then
    perform privado.invalido('localização inválida');
  end if;
  if p_quando is not null then
    if p_quando > v_agora + interval '2 minutes' then
      perform privado.invalido('a hora da marcação está no futuro; confira o relógio do aparelho');
    end if;
    if p_quando < v_agora - interval '8 hours' then
      perform privado.invalido('marcação feita sem internet há mais de 8 horas; peça o ajuste pelo espelho de presença');
    end if;
    v_quando := least(p_quando, v_agora);
    v_atraso := greatest(0, round(extract(epoch from v_agora - v_quando))::integer);
  end if;

  v_p := privado.jornada_aberta(v_uid);
  if v_p.id is null and exists (select 1 from public.presencas
                                 where oficineiro_id = v_uid and data = (v_quando at time zone 'America/Sao_Paulo')::date) then
    perform privado.invalido('a jornada de hoje já foi encerrada');
  end if;
  v_prox := privado.proxima_marcacao(v_p);
  if not (p_tipo = v_prox or (p_tipo = 'saida' and v_prox = 'saida_almoco')) then
    perform privado.invalido('esta marcação não é a próxima da sequência');
  end if;
  if v_p.id is not null and v_quando <= greatest(v_p.inicio, v_p.pausa_inicio, v_p.pausa_fim) then
    perform privado.invalido('a marcação precisa ser posterior à anterior');
  end if;

  select * into v_esc from public.escolas where id = coalesce(v_p.escola_id, privado.escola_atual());
  if v_esc.id is null then perform privado.invalido('você não está vinculado a uma escola'); end if;
  if p_lat is null then
    v_motivo := 'Sem localização';
  elsif v_esc.latitude is null or v_esc.longitude is null then
    v_motivo := 'Escola sem localização cadastrada';
  else
    v_dist := privado.distancia_m(p_lat, p_lng, v_esc.latitude, v_esc.longitude);
    if v_prec is not null and v_prec > greatest(v_esc.raio_m, 100) then
      v_motivo := 'Localização imprecisa';
    elsif v_dist > v_esc.raio_m then
      v_motivo := 'Fora do raio da escola';
    end if;
  end if;

  if v_motivo is not null then
    insert into public.presenca_tentativas (oficineiro_id, escola_id, tipo, precisao_m, distancia_m, motivo)
    values (v_uid, v_esc.id, p_tipo, v_prec, v_dist, v_motivo);
    return jsonb_build_object('aceita', false, 'motivo', v_motivo, 'distancia_m', v_dist, 'precisao_m', v_prec, 'raio_m', v_esc.raio_m);
  end if;

  if p_tipo = 'entrada' then
    insert into public.presencas (oficineiro_id, escola_id, data, inicio, distancia_inicio_m, horario_status, ponto)
    values (v_uid, v_esc.id, (v_quando at time zone 'America/Sao_Paulo')::date, v_quando, v_dist, 'dentro', true)
    returning * into v_p;
  elsif p_tipo = 'saida_almoco' then
    update public.presencas set pausa_inicio = v_quando where id = v_p.id returning * into v_p;
  elsif p_tipo = 'retorno_almoco' then
    update public.presencas set pausa_fim = v_quando where id = v_p.id returning * into v_p;
  else
    update public.presencas set fim = v_quando, distancia_fim_m = v_dist where id = v_p.id returning * into v_p;
    perform privado.calcular_dia(v_p.id);
  end if;

  insert into public.presenca_marcacoes (presenca_id, oficineiro_id, tipo, registrado_em, sem_internet, diferenca_relogio_s,
                                         precisao_m, distancia_m, dentro_raio)
  values (v_p.id, v_uid, p_tipo, v_quando, p_quando is not null, v_atraso, v_prec, v_dist, true)
  on conflict (presenca_id, tipo) do update
     set registrado_em = excluded.registrado_em, recebido_em = now(), sem_internet = excluded.sem_internet,
         diferenca_relogio_s = excluded.diferenca_relogio_s, precisao_m = excluded.precisao_m,
         distancia_m = excluded.distancia_m, dentro_raio = true;

  return jsonb_build_object('aceita', true, 'tipo', p_tipo, 'em', v_quando, 'distancia_m', v_dist,
                            'sem_internet', p_quando is not null);
end;
$$;

create or replace function privado.aplicar_ajuste_trecho(p_ajuste bigint)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_a public.presenca_ajustes;
  v_p public.presencas;
  v_tr public.presenca_trechos;
  v_ini timestamptz;
  v_fim timestamptz;
  v_original jsonb;
begin
  select * into v_a from public.presenca_ajustes where id = p_ajuste;
  v_ini := (v_a.data + v_a.entrada) at time zone 'America/Sao_Paulo';
  v_fim := (v_a.data + v_a.saida) at time zone 'America/Sao_Paulo';
  select * into v_p from public.presencas where oficineiro_id = v_a.oficineiro_id and data = v_a.data for update;
  if v_p.id is not null and not exists (select 1 from public.presenca_trechos where presenca_id = v_p.id) then
    perform privado.invalido('a presença deste dia foi registrada de outra forma');
  end if;
  if v_a.trecho_id is not null then
    select * into v_tr from public.presenca_trechos where id = v_a.trecho_id and presenca_id = v_p.id for update;
    if v_tr.id is null then perform privado.invalido('o trecho desta solicitação não existe mais'); end if;
    v_original := jsonb_build_object('escola_id', v_tr.escola_id, 'chegada', v_tr.chegada, 'saida', v_tr.saida);
  end if;
  perform privado.conferir_trecho(v_p.id, v_tr.id, v_ini, v_fim);
  if v_p.id is null then
    insert into public.presencas (oficineiro_id, escola_id, data, inicio, fim, horario_status, ponto)
    values (v_a.oficineiro_id, v_a.escola_id, v_a.data, v_ini, v_fim, 'dentro', true)
    returning * into v_p;
  end if;
  if v_tr.id is null then
    insert into public.presenca_trechos (presenca_id, oficineiro_id, escola_id, chegada, saida, ajustado)
    values (v_p.id, v_a.oficineiro_id, v_a.escola_id, v_ini, v_fim, true);
  else
    update public.presenca_trechos
       set escola_id = v_a.escola_id, chegada = v_ini, saida = v_fim, ajustado = true
     where id = v_tr.id;
  end if;
  perform privado.recompor_dia_integral(v_p.id);
  return v_original;
end;
$$;
revoke all on function privado.aplicar_ajuste_trecho(bigint) from public, anon, authenticated;

create or replace function privado.decidir_ajuste(p_id bigint, p_aprovar boolean, p_obs text default null)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_a public.presenca_ajustes;
  v_p public.presencas;
  v_n public.presencas;
  v_original jsonb;
begin
  if not privado.acesso_ok() or (privado.papel_atual() is distinct from 'direcao' and not privado.eh_admin()) then
    perform privado.negar();
  end if;
  select * into v_a from public.presenca_ajustes where id = p_id for update;
  if v_a.id is null or not privado.ve_escola(v_a.escola_id) then perform privado.invalido('solicitação não encontrada'); end if;
  if v_a.status <> 'em_analise' then perform privado.invalido('esta solicitação já foi analisada'); end if;
  if not coalesce(p_aprovar, false) and length(trim(coalesce(p_obs, ''))) < 5 then
    perform privado.invalido('explique por que a solicitação foi recusada');
  end if;
  if v_a.integral then
    if coalesce(p_aprovar, false) and v_a.tipo <> 'falta' then
      v_original := privado.aplicar_ajuste_trecho(v_a.id);
    end if;
    update public.presenca_ajustes
       set status = case when p_aprovar then 'aprovada' else 'recusada' end,
           analisado_por = auth.uid(), analisado_em = now(),
           analise_obs = nullif(left(trim(coalesce(p_obs, '')), 500), ''),
           original = v_original
     where id = p_id;
    return;
  end if;
  if coalesce(p_aprovar, false) and v_a.tipo <> 'falta' then
    select * into v_p from public.presencas where oficineiro_id = v_a.oficineiro_id and data = v_a.data for update;
    v_n := privado.horarios_ajustados(v_p, v_a.data, v_a.entrada, v_a.saida_almoco, v_a.retorno_almoco, v_a.saida);
    if v_p.id is null then
      insert into public.presencas (oficineiro_id, escola_id, data, inicio, pausa_inicio, pausa_fim, fim, horario_status, ponto)
      values (v_a.oficineiro_id, v_a.escola_id, v_a.data, v_n.inicio, v_n.pausa_inicio, v_n.pausa_fim, v_n.fim, 'dentro', true)
      returning * into v_n;
    else
      update public.presencas
         set inicio = v_n.inicio, pausa_inicio = v_n.pausa_inicio, pausa_fim = v_n.pausa_fim, fim = v_n.fim
       where id = v_p.id
      returning * into v_n;
    end if;
    perform privado.calcular_dia(v_n.id);
  end if;
  update public.presenca_ajustes
     set status = case when p_aprovar then 'aprovada' else 'recusada' end,
         analisado_por = auth.uid(), analisado_em = now(),
         analise_obs = nullif(left(trim(coalesce(p_obs, '')), 500), ''),
         original = case when p_aprovar and v_p.id is not null
                         then jsonb_build_object('entrada', v_p.inicio, 'saida_almoco', v_p.pausa_inicio,
                                                 'retorno_almoco', v_p.pausa_fim, 'saida', v_p.fim) end
   where id = p_id;
end;
$$;

drop function if exists privado.espelho_dias(uuid, date, date);
create or replace function privado.espelho_dias(p_oficineiro uuid, p_ini date, p_fim date)
returns table(data date, entrada timestamptz, saida_almoco timestamptz, retorno_almoco timestamptz, saida timestamptz,
              trabalhado_min integer, contabilizado_min integer, nao_contabilizado_min integer, situacao text, ajuste text,
              sem_internet jsonb, trechos jsonb)
language sql stable security definer set search_path = ''
as $$
  with d as (
    select g::date as data from generate_series(p_ini, least(p_fim, privado.hoje()), interval '1 day') g
  )
  select d.data, p.inicio, p.pausa_inicio, p.pausa_fim, p.fim,
         case when p.fim is not null then privado.trabalhado_dia(p) end,
         case when p.fim is not null then least(privado.trabalhado_dia(p), privado.limite_dia()) end,
         case when p.fim is not null then greatest(0, privado.trabalhado_dia(p) - privado.limite_dia()) end,
         case when p.id is null then 'falta'
              when p.fim is null or (p.pausa_inicio is not null and p.pausa_fim is null) then 'pendente'
              when privado.trabalhado_dia(p) > privado.limite_dia() then 'acima_8h'
              else 'regular' end,
         (select a.status from public.presenca_ajustes a
           where a.oficineiro_id = p_oficineiro and a.data = d.data order by a.pedido_em desc limit 1),
         coalesce((select jsonb_agg(jsonb_build_object('tipo', m.tipo, 'atraso_s', m.diferenca_relogio_s)
                                    order by m.registrado_em)
                     from public.presenca_marcacoes m
                    where m.presenca_id = p.id and m.sem_internet), '[]'::jsonb)
         || coalesce((select jsonb_agg(x.item order by x.em)
                        from public.presenca_trechos t
                        cross join lateral (values (t.chegada, t.chegada_sem_internet,
                                                    jsonb_build_object('tipo', 'chegada', 'atraso_s', t.atraso_chegada_s)),
                                                   (t.saida, t.saida_sem_internet,
                                                    jsonb_build_object('tipo', 'saida', 'atraso_s', t.atraso_saida_s))) x(em, marcada, item)
                       where t.presenca_id = p.id and x.marcada
                         and (t.oficineiro_id = auth.uid() or privado.ve_escola(t.escola_id))), '[]'::jsonb),
         coalesce((select jsonb_agg(jsonb_build_object(
                             'id', t.id, 'escola_id', t.escola_id, 'escola', e.nome, 'sigla', e.sigla,
                             'chegada', t.chegada, 'saida', t.saida, 'ajustado', t.ajustado,
                             'minutos', case when t.saida is not null
                                             then greatest(0, extract(epoch from (t.saida - t.chegada)) / 60)::integer end)
                           order by t.chegada)
                     from public.presenca_trechos t join public.escolas e on e.id = t.escola_id
                    where t.presenca_id = p.id
                      and (t.oficineiro_id = auth.uid() or privado.ve_escola(t.escola_id))), '[]'::jsonb)
    from d
    left join public.presencas p on p.oficineiro_id = p_oficineiro and p.data = d.data
   where p.id is not null
      or (d.data < privado.hoje() and privado.oficinas_do_dia(p_oficineiro, d.data) is not null)
   order by d.data desc
$$;
revoke all on function privado.espelho_dias(uuid, date, date) from public, anon, authenticated;

create or replace function privado.espelho_oficineiro(p_oficineiro uuid, p_competencia date default null)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_t text := privado.ciclo_tipo(p_oficineiro);
  v_comp date := coalesce(date_trunc('month', p_competencia)::date, privado.ciclo_de(privado.hoje(), v_t));
begin
  if not privado.acesso_ok() or privado.papel_atual() not in ('direcao', 'coordenador', 'gerente') then perform privado.negar(); end if;
  if not exists (select 1 from public.perfis p
                  where p.id = p_oficineiro and p.papel = 'oficineiro'
                    and (privado.ve_escola(p.escola_id) or privado.ve_oficineiro_por_trecho(p.id))) then
    perform privado.invalido('oficineiro não encontrado');
  end if;
  return jsonb_build_object(
    'competencia', v_comp,
    'ciclo', v_t,
    'inicio', privado.ciclo_inicio(v_comp, v_t),
    'fim', privado.ciclo_fim(v_comp, v_t),
    'assinado_em', (select a.assinado_em from public.espelho_assinaturas a where a.oficineiro_id = p_oficineiro and a.competencia = v_comp),
    'dias', coalesce((select jsonb_agg(to_jsonb(x)) from privado.espelho_dias(p_oficineiro, privado.ciclo_inicio(v_comp, v_t), privado.ciclo_fim(v_comp, v_t)) x
                       where privado.ve_escola((select p.escola_id from public.perfis p where p.id = p_oficineiro))
                          or jsonb_array_length(x.trechos) > 0), '[]'::jsonb));
end;
$$;

drop policy if exists espelho_assinaturas_ler on public.espelho_assinaturas;
create policy espelho_assinaturas_ler on public.espelho_assinaturas for select to authenticated
  using ((select privado.acesso_ok())
         and (oficineiro_id = (select auth.uid())
              or (select privado.papel_atual()) in ('coordenador', 'gerente')
              or ((select privado.papel_atual()) = 'direcao'
                  and exists (select 1 from public.perfis p
                               where p.id = espelho_assinaturas.oficineiro_id
                                 and (privado.ve_escola(p.escola_id) or privado.ve_oficineiro_por_trecho(p.id))))));

create or replace function privado.painel_presenca()
returns table(oficineiro_id uuid, nome text, escola_id smallint, escola text, turno text, oficina text,
              entrada timestamptz, saida_almoco timestamptz, retorno_almoco timestamptz, saida timestamptz,
              trabalhado_min integer, situacao text, escalado boolean, atualizado_em timestamptz)
language plpgsql stable security definer set search_path = ''
as $$
declare
  v_agora timestamptz := now();
  v_hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  if not privado.acesso_ok() or privado.papel_atual() not in ('direcao', 'coordenador', 'gerente') then perform privado.negar(); end if;
  return query
  select * from (
    select o.id, o.nome, e.id, e.nome, o.turno, privado.oficinas_do_dia(o.id, v_hoje),
           p.inicio, p.pausa_inicio, p.pausa_fim, p.fim,
           case when p.id is null then 0 else privado.trabalhado_dia(p, v_agora) end,
           case when p.id is null then 'sem_registro'
                when p.fim is not null then 'encerrado'
                when p.pausa_inicio is not null and p.pausa_fim is null then 'almoco'
                when privado.trabalhado_dia(p, v_agora) >= privado.limite_dia() - 30 then 'perto_limite'
                else 'trabalhando' end,
           privado.oficinas_do_dia(o.id, v_hoje) is not null,
           v_agora
      from public.perfis o
      join public.escolas e on e.id = o.escola_id
      left join lateral (
        select x.* from public.presencas x
         where x.oficineiro_id = o.id and (x.data = v_hoje or (x.fim is null and x.inicio > v_agora - interval '16 hours'))
         order by x.inicio desc limit 1
      ) p on true
     where o.papel = 'oficineiro' and o.ativo and privado.ve_escola(o.escola_id) and o.cargo is distinct from 'tempo_integral'
    union all
    select o.id, o.nome, e.id, e.nome, o.turno, null::text,
           min(t.chegada), null::timestamptz, null::timestamptz,
           case when bool_or(t.saida is null) then null else max(t.saida) end,
           sum(greatest(0, extract(epoch from (coalesce(t.saida, v_agora) - t.chegada)) / 60)::integer)::integer,
           case when not bool_or(t.saida is null) then 'saiu'
                when p.dia_min >= privado.limite_dia() - 30 then 'perto_limite'
                else 'trabalhando' end,
           false,
           v_agora
      from public.perfis o
      join lateral (
        select x.id, privado.trabalhado_dia(x, v_agora) as dia_min from public.presencas x
         where x.oficineiro_id = o.id and (x.data = v_hoje or (x.fim is null and x.inicio > v_agora - interval '16 hours'))
         order by x.inicio desc limit 1
      ) p on true
      join public.presenca_trechos t on t.presenca_id = p.id
      join public.escolas e on e.id = t.escola_id
     where o.papel = 'oficineiro' and o.ativo and o.cargo = 'tempo_integral' and privado.ve_escola(t.escola_id)
     group by o.id, o.nome, e.id, e.nome, o.turno, p.id, p.dia_min
  ) linhas
  order by 4, 2;
end;
$$;

create or replace function privado.escola_principal(p_oficineiro uuid, p_ini date, p_fim date)
returns smallint
language sql stable security definer set search_path = ''
as $$
  select t.escola_id
    from public.presenca_trechos t
    join public.presencas p on p.id = t.presenca_id
   where t.oficineiro_id = p_oficineiro and p.data between p_ini and p_fim
   group by t.escola_id
   order by sum(extract(epoch from (coalesce(t.saida, t.chegada) - t.chegada))) desc, min(t.chegada), t.escola_id
   limit 1
$$;
revoke all on function privado.escola_principal(uuid, date, date) from public, anon, authenticated;

create or replace function privado.fechar_relatorio(p_competencia date)
returns bigint
language plpgsql security definer set search_path = ''
as $$
declare
  v_comp date := date_trunc('month', p_competencia)::date;
  v_t text := privado.ciclo_tipo(auth.uid());
  v_escola smallint;
  v_id bigint;
begin
  if privado.papel_atual() is distinct from 'oficineiro' or not privado.acesso_ok() then perform privado.negar(); end if;
  if v_comp > privado.ciclo_de(privado.hoje(), v_t) then perform privado.invalido('não é possível fechar um ciclo futuro'); end if;
  if v_comp >= privado.ciclo_de(privado.hoje(), v_t)
     and not exists (select 1 from public.relatorios_mensais r
                      where r.oficineiro_id = auth.uid() and r.competencia = v_comp and r.status = 'devolvido') then
    perform privado.invalido('o ciclo ainda não terminou: ele fecha sozinho depois do último dia');
  end if;
  v_escola := privado.escola_atual();
  if privado.eh_integral(auth.uid()) then
    v_escola := coalesce(privado.escola_principal(auth.uid(), privado.ciclo_inicio(v_comp, v_t), privado.ciclo_fim(v_comp, v_t)),
                         (select r.escola_id from public.relatorios_mensais r where r.oficineiro_id = auth.uid() and r.competencia = v_comp),
                         v_escola);
    if v_escola is null then perform privado.invalido('não há presença registrada neste ciclo'); end if;
  end if;
  insert into public.relatorios_mensais (oficineiro_id, escola_id, competencia, status)
  values (auth.uid(), v_escola, v_comp, 'fechado')
  on conflict (oficineiro_id, competencia) do update
     set status = 'fechado', fechado_em = now(), motivo_devolucao = null,
         direcao_por = null, direcao_em = null, coordenacao_por = null, coordenacao_em = null
   where public.relatorios_mensais.status = 'devolvido'
  returning id into v_id;
  if v_id is null then perform privado.invalido('este ciclo já está fechado'); end if;
  return v_id;
end;
$$;

create or replace function privado.garantir_relatorios(p_competencia date)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v_comp date := date_trunc('month', p_competencia)::date;
begin
  insert into public.relatorios_mensais (oficineiro_id, escola_id, competencia, status, fechado_em)
  select p.id, p.escola_id, v_comp, 'fechado', (c.fim::timestamp at time zone 'America/Sao_Paulo')
    from public.perfis p
    cross join lateral (
      select t, privado.ciclo_inicio(v_comp, t) as ini, privado.ciclo_fim(v_comp, t) + 1 as fim
        from (select privado.ciclo_tipo(p.id) as t) x
    ) c
   where p.papel::text = 'oficineiro'
     and p.cargo is distinct from 'tempo_integral'
     and p.escola_id is not null
     and privado.ve_escola(p.escola_id)
     and v_comp < privado.ciclo_de(privado.hoje(), c.t)
     and (exists (select 1 from public.presencas x where x.oficineiro_id = p.id and x.data >= c.ini and x.data < c.fim)
          or exists (select 1 from public.aulas_registro x where x.oficineiro_id = p.id and x.data >= c.ini and x.data < c.fim)
          or exists (select 1 from public.grade_aulas g
                      where g.oficineiro_id = p.id
                        and g.ano_letivo between extract(year from c.ini) and extract(year from c.fim - 1)
                        and g.criado_em < (c.fim::timestamp at time zone 'America/Sao_Paulo')))
  on conflict (oficineiro_id, competencia) do nothing;

  insert into public.relatorios_mensais (oficineiro_id, escola_id, competencia, status, fechado_em)
  select p.id, c.escola, v_comp, 'fechado', (c.fim::timestamp at time zone 'America/Sao_Paulo')
    from public.perfis p
    cross join lateral (
      select y.t, y.fim, coalesce(privado.escola_principal(p.id, y.ini, y.fim - 1), p.escola_id) as escola
        from (select x.t, privado.ciclo_inicio(v_comp, x.t) as ini, privado.ciclo_fim(v_comp, x.t) + 1 as fim
                from (select privado.ciclo_tipo(p.id) as t) x) y
    ) c
   where p.papel::text = 'oficineiro'
     and p.cargo = 'tempo_integral'
     and c.escola is not null
     and privado.ve_escola(c.escola)
     and v_comp < privado.ciclo_de(privado.hoje(), c.t)
     and exists (select 1 from public.presencas x
                  where x.oficineiro_id = p.id and x.data >= privado.ciclo_inicio(v_comp, c.t) and x.data < c.fim)
  on conflict (oficineiro_id, competencia) do nothing;
end;
$$;

create or replace function privado.alterar_escola(p_usuario uuid, p_escola smallint, p_vale date, p_motivo text)
returns text
language plpgsql security definer set search_path = ''
as $$
declare
  v_p public.perfis;
  v_hoje date := privado.hoje();
begin
  if not coalesce(privado.gestor_ok(), false) then perform privado.negar(); end if;
  if p_usuario is null or p_usuario = auth.uid() then perform privado.invalido('não é possível alterar a própria conta'); end if;
  perform privado.aplicar_mudancas_escola();
  select * into v_p from public.perfis where id = p_usuario for update;
  if v_p.id is null or v_p.papel <> 'oficineiro' or not v_p.ativo then perform privado.invalido('somente contas ativas de oficineiro mudam de escola'); end if;
  if v_p.cargo = 'tempo_integral' then perform privado.invalido('o cargo Oficineiro não tem escola fixa: a escola vem de cada marcação de presença'); end if;
  if not exists (select 1 from public.escolas where id = p_escola and ativa) then perform privado.invalido('escola não encontrada'); end if;
  if p_escola = v_p.escola_id then perform privado.invalido('o oficineiro já atua nesta escola'); end if;
  if p_motivo is null or p_motivo not in ('Remanejamento do núcleo', 'Solicitação da SEMED', 'Ampliação de atendimento', 'Outro') then
    perform privado.invalido('escolha o motivo da alteração');
  end if;
  if p_vale is null or p_vale < v_hoje or p_vale > v_hoje + 180 then perform privado.invalido('a data precisa ser de hoje até 6 meses à frente'); end if;
  if p_vale = v_hoje and not privado.eh_admin() then perform privado.invalido('a mudança vale a partir do próximo dia; só o Administrador aplica na hora'); end if;
  update public.mudancas_escola set cancelada_em = now()
   where usuario_id = p_usuario and aplicada_em is null and cancelada_em is null;
  insert into public.mudancas_escola (usuario_id, escola_anterior, escola_nova, vale_a_partir, motivo, criado_por)
  values (p_usuario, v_p.escola_id, p_escola, p_vale, p_motivo, auth.uid());
  if p_vale <= v_hoje then
    perform privado.aplicar_mudancas_escola();
    return 'aplicada';
  end if;
  return 'agendada';
end;
$$;

create or replace function privado.alterar_cargo(p_usuario uuid, p_cargo text, p_motivo text)
returns void
language plpgsql security definer set search_path = ''
as $$
declare
  v public.perfis;
  v_motivo text;
begin
  if not (coalesce(privado.gestor_ok(), false) or privado.eh_admin()) then perform privado.negar(); end if;
  if p_usuario = auth.uid() then perform privado.negar(); end if;
  if p_cargo is null or p_cargo not in ('inclusao_digital', 'tempo_integral') then perform privado.invalido('cargo inválido'); end if;
  v_motivo := privado.admin_motivo(p_motivo);
  select * into v from public.perfis where id = p_usuario and removido_em is null for update;
  if v.id is null or v.papel::text <> 'oficineiro' then perform privado.invalido('o cargo só vale para contas de oficineiro'); end if;
  if v.cargo = p_cargo then perform privado.invalido('nada foi alterado'); end if;
  if p_cargo = 'inclusao_digital' and v.escola_id is null then
    perform privado.invalido('esta conta não tem escola; o Oficineiro de Inclusão Digital precisa de uma escola fixa');
  end if;
  if p_cargo = 'tempo_integral' and exists (
    select 1 from public.grade_aulas g
     where g.oficineiro_id = v.id and g.tipo <> 'P'
       and g.ano_letivo >= extract(year from privado.hoje())::smallint
  ) then
    perform privado.invalido('a grade desta conta tem aulas regulares ou formações de professores; remova-as antes de mudar o cargo');
  end if;
  if p_cargo = 'tempo_integral' then
    update public.mudancas_escola set cancelada_em = now()
     where usuario_id = v.id and aplicada_em is null and cancelada_em is null;
  end if;
  update public.perfis set cargo = p_cargo where id = v.id;
  perform auditoria.registrar('ALTERAR_CARGO', 'perfis', v.id::text, jsonb_build_object(
    'cargo', jsonb_build_object('de', v.cargo, 'para', p_cargo),
    'motivo', v_motivo));
end;
$$;

revoke all on function privado.escolas_proximas(double precision, double precision, integer),
  privado.marcar_trecho(text, smallint, double precision, double precision, integer, timestamptz),
  privado.meu_dia_integral(), privado.solicitar_ajuste_trecho(text, date, smallint, bigint, time, time, text)
  from public, anon;
grant execute on function privado.escolas_proximas(double precision, double precision, integer),
  privado.marcar_trecho(text, smallint, double precision, double precision, integer, timestamptz),
  privado.meu_dia_integral(), privado.solicitar_ajuste_trecho(text, date, smallint, bigint, time, time, text)
  to authenticated;

create or replace function public.escolas_proximas(p_lat double precision, p_lng double precision, p_precisao integer default null)
returns table(escola_id smallint, sigla text, nome text, distancia_m integer, raio_m smallint, dentro boolean)
language sql stable security invoker set search_path = ''
as $$ select * from privado.escolas_proximas(p_lat, p_lng, p_precisao) $$;

create or replace function public.marcar_trecho(
  p_tipo text, p_escola smallint, p_lat double precision, p_lng double precision,
  p_precisao integer default null, p_quando timestamptz default null
)
returns jsonb language sql security invoker set search_path = ''
as $$ select privado.marcar_trecho(p_tipo, p_escola, p_lat, p_lng, p_precisao, p_quando) $$;

create or replace function public.meu_dia_integral()
returns jsonb language sql stable security invoker set search_path = ''
as $$ select privado.meu_dia_integral() $$;

create or replace function public.solicitar_ajuste_trecho(
  p_tipo text, p_data date, p_escola smallint default null, p_trecho bigint default null,
  p_chegada time default null, p_saida time default null, p_motivo text default null
)
returns bigint language sql security invoker set search_path = ''
as $$ select privado.solicitar_ajuste_trecho(p_tipo, p_data, p_escola, p_trecho, p_chegada, p_saida, p_motivo) $$;

revoke all on function public.escolas_proximas(double precision, double precision, integer),
  public.marcar_trecho(text, smallint, double precision, double precision, integer, timestamptz),
  public.meu_dia_integral(), public.solicitar_ajuste_trecho(text, date, smallint, bigint, time, time, text)
  from public, anon;
grant execute on function public.escolas_proximas(double precision, double precision, integer),
  public.marcar_trecho(text, smallint, double precision, double precision, integer, timestamptz),
  public.meu_dia_integral(), public.solicitar_ajuste_trecho(text, date, smallint, bigint, time, time, text)
  to authenticated;
