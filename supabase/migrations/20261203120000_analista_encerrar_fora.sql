alter table public.presencas_analista add column if not exists justificativa text
  check (justificativa is null or length(justificativa) between 5 and 300);
alter table public.presencas_analista drop constraint if exists presencas_analista_conferencia_check;
alter table public.presencas_analista add constraint presencas_analista_conferencia_check
  check (conferencia in ('Fora do raio', 'Sem localização', 'Escola sem localização', 'Encerrada em outro dia',
                         'Encerrada fora da escola'));

create or replace function privado.encerrar_presenca_justificada(
  p_saida time, p_justificativa text, p_lat double precision default null, p_lng double precision default null
)
returns jsonb
language plpgsql security definer set search_path = ''
as $$
declare
  v_uid uuid := auth.uid();
  v_p public.presencas_analista;
  v_e public.escolas;
  v_fim timestamptz;
  v_dist integer;
  v_just text := nullif(regexp_replace(trim(coalesce(p_justificativa, '')), '\s+', ' ', 'g'), '');
begin
  if not privado.acesso_ok() or privado.papel_atual() is distinct from 'analista' then perform privado.negar(); end if;
  if p_saida is null then perform privado.invalido('informe o horário em que saiu da escola'); end if;
  if v_just is null or length(v_just) < 5 then perform privado.invalido('escreva a justificativa com pelo menos 5 caracteres'); end if;
  if length(v_just) > 300 then perform privado.invalido('justificativa com até 300 caracteres'); end if;
  if (p_lat is null) <> (p_lng is null) or p_lat not between -90 and 90 or p_lng not between -180 and 180 then
    perform privado.invalido('localização inválida');
  end if;

  select * into v_p from public.presencas_analista where analista_id = v_uid and fim is null for update;
  if v_p.id is null then perform privado.invalido('não há presença em andamento para encerrar'); end if;

  v_fim := (v_p.data + p_saida) at time zone 'America/Sao_Paulo';
  if v_fim <= v_p.inicio then perform privado.invalido('o horário de saída deve ser depois da entrada'); end if;
  if v_fim > now() then perform privado.invalido('o horário de saída não pode ser no futuro'); end if;

  select * into v_e from public.escolas where id = v_p.escola_id;
  if p_lat is not null and v_e.latitude is not null and v_e.longitude is not null then
    v_dist := privado.distancia_m(p_lat, p_lng, v_e.latitude, v_e.longitude);
  end if;

  update public.presencas_analista
     set fim = v_fim, distancia_fim_m = v_dist, conferencia = 'Encerrada fora da escola', justificativa = v_just
   where id = v_p.id
  returning * into v_p;
  return jsonb_build_object('id', v_p.id, 'escola_id', v_p.escola_id, 'inicio', v_p.inicio, 'fim', v_p.fim,
                            'distancia_m', v_dist, 'conferencia', v_p.conferencia, 'agenda_id', v_p.agenda_id);
end;
$$;

create or replace function public.encerrar_presenca_justificada(
  p_saida time, p_justificativa text, p_lat double precision default null, p_lng double precision default null
)
returns jsonb language sql security invoker set search_path = ''
as $$ select privado.encerrar_presenca_justificada(p_saida, p_justificativa, p_lat, p_lng) $$;

revoke all on function
  privado.encerrar_presenca_justificada(time, text, double precision, double precision),
  public.encerrar_presenca_justificada(time, text, double precision, double precision)
  from public, anon;
grant execute on function
  privado.encerrar_presenca_justificada(time, text, double precision, double precision),
  public.encerrar_presenca_justificada(time, text, double precision, double precision)
  to authenticated;
