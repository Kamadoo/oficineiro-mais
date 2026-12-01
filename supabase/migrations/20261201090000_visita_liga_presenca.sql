create or replace function privado.registrar_visita(p jsonb)
returns bigint
language plpgsql security definer set search_path = ''
as $$
declare
  v public.visitas;
  v_ag public.visitas_agenda;
  v_pr public.presencas_analista;
  v_id bigint;
begin
  if not privado.acesso_ok() or privado.papel_atual() is distinct from 'analista' then perform privado.negar(); end if;
  if jsonb_typeof(p) is distinct from 'object' then perform privado.invalido('dados da visita inválidos'); end if;
  v := privado.dados_visita(p);
  if v.data < privado.hoje() - 30 then perform privado.invalido('registre visitas dos últimos 30 dias'); end if;
  if nullif(p ->> 'agenda_id', '') is not null then
    select * into v_ag from public.visitas_agenda where id = (p ->> 'agenda_id')::bigint for update;
    if v_ag.id is null or v_ag.analista_id <> auth.uid() or v_ag.status <> 'agendada' or v_ag.escola_id <> v.escola_id then
      perform privado.invalido('a visita da agenda não confere com a escola');
    end if;
  else
    select * into v_ag from public.visitas_agenda
     where analista_id = auth.uid() and escola_id = v.escola_id and data = v.data and status = 'agendada'
     order by hora nulls last, id limit 1 for update;
  end if;
  if nullif(p ->> 'presenca_id', '') is not null then
    select * into v_pr from public.presencas_analista where id = (p ->> 'presenca_id')::bigint;
    if v_pr.id is null or v_pr.analista_id <> auth.uid() or v_pr.escola_id <> v.escola_id or v_pr.data <> v.data then
      perform privado.invalido('a presença informada não confere com a visita');
    end if;
    if exists (select 1 from public.visitas where presenca_id = v_pr.id) then
      perform privado.invalido('esta presença já tem visita registrada');
    end if;
  else
    select pa.* into v_pr from public.presencas_analista pa
     where pa.analista_id = auth.uid() and pa.escola_id = v.escola_id and pa.data = v.data
       and not exists (select 1 from public.visitas w where w.presenca_id = pa.id)
     order by (v_ag.id is not null and pa.agenda_id = v_ag.id) desc, pa.inicio desc
     limit 1 for update;
  end if;
  insert into public.visitas (analista_id, escola_id, data, tipo, subtipo, participantes, solucao, observacao,
                              objetivo, engajamento, boas_praticas, dificuldades, ocorrencias, ocorrencia_obs, agenda_id, presenca_id,
                              turma, turmas, oficineiro_id)
  values (auth.uid(), v.escola_id, v.data, v.tipo, v.subtipo, v.participantes, v.solucao, v.observacao,
          v.objetivo, v.engajamento, v.boas_praticas, v.dificuldades, v.ocorrencias, v.ocorrencia_obs, v_ag.id, v_pr.id,
          v.turma, v.turmas, v.oficineiro_id)
  returning id into v_id;
  if v_ag.id is not null then
    update public.visitas_agenda set status = 'realizada', visita_id = v_id where id = v_ag.id;
  end if;
  return v_id;
end;
$$;

create or replace function privado.ligar_visita_a_presenca()
returns trigger
language plpgsql security definer set search_path = ''
as $$
begin
  update public.visitas w
     set presenca_id = new.id
   where w.id = (select x.id from public.visitas x
                  where x.analista_id = new.analista_id and x.escola_id = new.escola_id and x.data = new.data
                    and x.presenca_id is null
                  order by (new.agenda_id is not null and x.agenda_id = new.agenda_id) desc, x.criado_em desc
                  limit 1);
  return new;
end;
$$;

revoke all on function privado.ligar_visita_a_presenca() from public, anon, authenticated;

drop trigger if exists presenca_analista_liga_visita on public.presencas_analista;
create trigger presenca_analista_liga_visita
  after insert on public.presencas_analista
  for each row execute function privado.ligar_visita_a_presenca();

with pares as (
  select w.id as visita_id, pa.id as presenca_id,
         count(*) over (partition by w.id) as por_visita,
         count(*) over (partition by pa.id) as por_presenca
    from public.visitas w
    join public.presencas_analista pa
      on pa.analista_id = w.analista_id and pa.escola_id = w.escola_id and pa.data = w.data
   where w.presenca_id is null
     and not exists (select 1 from public.visitas y where y.presenca_id = pa.id)
)
update public.visitas w
   set presenca_id = pares.presenca_id
  from pares
 where w.id = pares.visita_id and pares.por_visita = 1 and pares.por_presenca = 1;
