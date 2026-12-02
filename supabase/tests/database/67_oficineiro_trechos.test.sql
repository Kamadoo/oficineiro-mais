begin;
create extension if not exists pgtap with schema extensions;
create or replace function privado.hoje() returns date language sql stable set search_path = ''
  as $$ select coalesce(nullif(current_setting('t.hoje', true), '')::date, (now() at time zone 'America/Sao_Paulo')::date) $$;
select plan(48);

insert into public.carteiras values ('TR1', 'TR1 - Teste'), ('TR2', 'TR2 - Teste');
insert into public.escolas (sigla, nome, carteira_id, latitude, longitude, raio_m) values
  ('Tra', 'Tra - Escola Trecho A', 'TR1', -19.9800, -43.8500, 80),
  ('Trb', 'Trb - Escola Trecho B', 'TR2', -19.9900, -43.8600, 80);
insert into auth.users (id, email, encrypted_password) values
  ('00000000-0000-0000-0000-0000000f2a01', 'of.integral@exemplo.test', 'hash'),
  ('00000000-0000-0000-0000-0000000f2a02', 'of.digital@exemplo.test', 'hash'),
  ('00000000-0000-0000-0000-0000000f2b01', 'dir.tra@exemplo.test', 'hash'),
  ('00000000-0000-0000-0000-0000000f2b02', 'dir.trb@exemplo.test', 'hash'),
  ('00000000-0000-0000-0000-0000000f2c01', 'co.trecho@exemplo.test', 'hash'),
  ('00000000-0000-0000-0000-0000000f2e01', 'an.tra@exemplo.test', 'hash'),
  ('00000000-0000-0000-0000-0000000f2e02', 'an.trb@exemplo.test', 'hash'),
  ('00000000-0000-0000-0000-0000000f2a09', 'of.sem.escola@exemplo.test', 'hash');

select lives_ok($$insert into public.perfis (id, nome, papel, cargo, usuario, trocar_senha)
                  values ('00000000-0000-0000-0000-0000000f2a01', 'Oficineiro Integral', 'oficineiro', 'tempo_integral', 'of.integral', false)$$,
                'conta do cargo Oficineiro é criada sem escola');
select throws_ok($$insert into public.perfis (id, nome, papel, usuario, trocar_senha)
                   values ('00000000-0000-0000-0000-0000000f2a09', 'Oficineiro Sem Escola', 'oficineiro', 'of.sem.escola', false)$$,
                 '23514', null, 'Oficineiro de Inclusão Digital continua exigindo escola');

insert into public.perfis (id, nome, papel, escola_id, usuario, trocar_senha)
select x.id::uuid, x.nome, x.papel::public.papel, e.id, x.usuario, false
  from (values ('00000000-0000-0000-0000-0000000f2a02', 'Oficineiro Digital', 'oficineiro', 'of.digital', 'Tra'),
               ('00000000-0000-0000-0000-0000000f2b01', 'Direção Trecho A', 'direcao', 'dir.tra', 'Tra'),
               ('00000000-0000-0000-0000-0000000f2b02', 'Direção Trecho B', 'direcao', 'dir.trb', 'Trb'),
               ('00000000-0000-0000-0000-0000000f2c01', 'Coord Trecho', 'coordenador', 'co.trecho', null)) x(id, nome, papel, usuario, sig)
  left join public.escolas e on e.sigla = x.sig;
insert into public.perfis (id, nome, papel, carteira_id, usuario, trocar_senha) values
  ('00000000-0000-0000-0000-0000000f2e01', 'Analista Trecho A', 'analista', 'TR1', 'an.tra', false),
  ('00000000-0000-0000-0000-0000000f2e02', 'Analista Trecho B', 'analista', 'TR2', 'an.trb', false);

create function pg_temp.como(p_uid text, p_aal text default 'aal2') returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', p_aal)::text, true);
$$;
grant execute on function pg_temp.como(text, text) to authenticated;
create function pg_temp.antes(p_min integer) returns timestamptz language sql as $$
  select date_trunc('minute', clock_timestamp()) - make_interval(mins => p_min)
$$;
grant execute on function pg_temp.antes(integer) to authenticated;
select set_config('t.esc_a', (select id::text from public.escolas where sigla = 'Tra'), true);
select set_config('t.esc_b', (select id::text from public.escolas where sigla = 'Trb'), true);

select pg_temp.como('00000000-0000-0000-0000-0000000f2a02');
set local role authenticated;
select throws_ok($$select * from public.escolas_proximas(-19.98, -43.85)$$, '42501', null,
                 'o Oficineiro de Inclusão Digital não usa a sugestão de escolas');
select throws_ok($$select public.marcar_trecho('chegada', current_setting('t.esc_a')::smallint, -19.98, -43.85)$$, '42501', null,
                 'o Oficineiro de Inclusão Digital não marca trechos');
select is((public.marcar_presenca('entrada', -19.98, -43.85, 10))->>'aceita', 'true',
          'o Oficineiro de Inclusão Digital marca a entrada como antes');
reset role;

select pg_temp.como('00000000-0000-0000-0000-0000000f2a01');
set local role authenticated;
select is((select sigla from public.escolas_proximas(-19.9801, -43.8501, 10) limit 1), 'Tra',
          'a escola mais próxima vem primeiro na sugestão');
select is((select dentro from public.escolas_proximas(-19.9801, -43.8501, 10) where sigla = 'Tra'), true,
          'a sugestão indica quando a pessoa está dentro do raio');
select is((select dentro from public.escolas_proximas(-19.9801, -43.8501, 10) where sigla = 'Trb'), false,
          'a escola distante aparece fora do raio');
select throws_ok($$select public.marcar_presenca('entrada', -19.98, -43.85, 10)$$, '22023', null,
                 'o cargo Oficineiro não usa as 4 marcações');
select is((public.marcar_trecho('chegada', current_setting('t.esc_b')::smallint, -19.98, -43.85, 10, pg_temp.antes(50)))->>'aceita',
          'false', 'chegada fora do raio da escola escolhida é recusada');
select throws_ok($$select public.marcar_trecho('saida', null, -19.98, -43.85, 10)$$, '22023', null,
                 'saída sem chegada aberta é recusada');
select throws_ok($$select public.marcar_trecho('chegada', null, -19.98, -43.85, 10)$$, '22023', null,
                 'chegada sem escola é recusada');
select is((public.marcar_trecho('chegada', current_setting('t.esc_a')::smallint, -19.98, -43.85, 10, pg_temp.antes(40)))->>'aceita',
          'true', 'chegada dentro do raio da escola A é aceita');
select throws_ok($$select public.marcar_trecho('chegada', current_setting('t.esc_b')::smallint, -19.99, -43.86, 10, pg_temp.antes(35))$$,
                 '22023', null, 'nova chegada com trecho aberto é recusada');
select throws_ok($$select public.marcar_trecho('saida', current_setting('t.esc_b')::smallint, -19.98, -43.85, 10, pg_temp.antes(30))$$,
                 '22023', null, 'saída de outra escola é recusada');
select is((public.marcar_trecho('saida', null, -19.98, -43.85, 10, pg_temp.antes(30)))->>'aceita', 'true',
          'saída da escola A é aceita');
select is((public.meu_dia_integral())->>'proxima', 'chegada', 'depois da saída, a próxima marcação é uma chegada');
select is((public.marcar_trecho('chegada', current_setting('t.esc_b')::smallint, -19.99, -43.86, 10, pg_temp.antes(20)))->>'aceita',
          'true', 'chegada na escola B no mesmo dia é aceita');
select is((public.meu_dia_integral())->'aberto'->>'escola', 'Trb - Escola Trecho B', 'o trecho aberto mostra a escola B');
select is((public.marcar_trecho('saida', current_setting('t.esc_b')::smallint, -19.99, -43.86, 10, pg_temp.antes(10)))->>'aceita',
          'true', 'saída da escola B é aceita');
select is(jsonb_array_length((public.meu_dia_integral())->'trechos'), 2, 'o dia tem dois trechos');
select is(((public.meu_dia_integral())->>'trabalhado_min')::int, 20, 'as horas do dia são a soma dos trechos');
select is((select count(*)::int from public.presencas where oficineiro_id = auth.uid()), 1,
          'os trechos ficam no registro único do dia');
select throws_ok($$select public.solicitar_ajuste('esquecimento', privado.hoje(), '08:00', null, null, '12:00', 'motivo de teste')$$,
                 '22023', null, 'o cargo Oficineiro pede ajuste pelo trecho');
reset role;

select is((select trabalhado_min from public.presencas where oficineiro_id = '00000000-0000-0000-0000-0000000f2a01'), 20,
          'o total gravado no dia é a soma dos trechos');
select is((select count(*)::int from public.presenca_tentativas
            where oficineiro_id = '00000000-0000-0000-0000-0000000f2a01' and tipo = 'chegada'), 1,
          'a chegada recusada fica registrada como tentativa');

select pg_temp.como('00000000-0000-0000-0000-0000000f2b01');
set local role authenticated;
select is((select count(*)::int from public.presenca_trechos), 1, 'a direção da escola A vê só o trecho da escola A');
select is((select count(*)::int from public.perfis where id = '00000000-0000-0000-0000-0000000f2a01'), 1,
          'a direção da escola A vê o oficineiro que marcou na escola');
select is((select situacao || ' ' || trabalhado_min from public.painel_presenca()
            where oficineiro_id = '00000000-0000-0000-0000-0000000f2a01'), 'saiu 10',
          'o painel da direção mostra o trecho da escola com as horas dele');
select is(jsonb_array_length((public.espelho_oficineiro('00000000-0000-0000-0000-0000000f2a01'))->'dias'->0->'trechos'), 1,
          'o espelho visto pela direção mostra só o trecho da escola');
reset role;

select pg_temp.como('00000000-0000-0000-0000-0000000f2b02');
set local role authenticated;
select is((select escola from public.painel_presenca() where oficineiro_id = '00000000-0000-0000-0000-0000000f2a01'),
          'Trb - Escola Trecho B', 'o painel da direção da escola B mostra o trecho da escola B');
select is((select count(*)::int from public.presencas where oficineiro_id = '00000000-0000-0000-0000-0000000f2a01'), 1,
          'a direção da escola B vê o dia em que houve trecho na escola');
reset role;

select pg_temp.como('00000000-0000-0000-0000-0000000f2e02');
set local role authenticated;
select is((select count(*)::int from public.presenca_trechos), 1, 'o analista vê só os trechos das escolas da carteira');
reset role;

select pg_temp.como('00000000-0000-0000-0000-0000000f2c01');
set local role authenticated;
select is((select count(*)::int from public.presenca_trechos where oficineiro_id = '00000000-0000-0000-0000-0000000f2a01'), 2,
          'a coordenação vê todos os trechos');
select is((select count(*)::int from public.painel_presenca() where oficineiro_id = '00000000-0000-0000-0000-0000000f2a01'), 2,
          'o painel da coordenação mostra uma linha por escola do dia');
select throws_ok($$select public.alterar_escola('00000000-0000-0000-0000-0000000f2a01', current_setting('t.esc_a')::smallint,
                                                privado.hoje() + 1, 'Outro')$$,
                 '22023', null, 'o cargo Oficineiro não tem mudança de escola');
select throws_ok($$select public.alterar_cargo('00000000-0000-0000-0000-0000000f2a01', 'inclusao_digital', 'motivo de teste suficiente')$$,
                 '22023', null, 'conta sem escola não vira Oficineiro de Inclusão Digital');
reset role;

select pg_temp.como('00000000-0000-0000-0000-0000000f2a02');
set local role authenticated;
select is((select count(*)::int from public.presenca_trechos), 0, 'outro oficineiro não vê trechos');
reset role;

select set_config('t.hoje', '2026-12-10', true);
select pg_temp.como('00000000-0000-0000-0000-0000000f2a01');
set local role authenticated;
select lives_ok($$select public.solicitar_ajuste_trecho('esquecimento', '2026-12-09', current_setting('t.esc_a')::smallint, null,
                                                        '08:00', '12:00', 'esqueci de marcar')$$,
                'o oficineiro pede um trecho esquecido com escola e horários');
select throws_ok($$select public.solicitar_ajuste_trecho('esquecimento', '2026-12-09', current_setting('t.esc_b')::smallint, null,
                                                         '13:00', '15:00', 'esqueci de marcar')$$,
                 '22023', null, 'só uma solicitação em análise por dia');
reset role;

select set_config('t.ajuste', (select id::text from public.presenca_ajustes
                                where oficineiro_id = '00000000-0000-0000-0000-0000000f2a01' and data = '2026-12-09'), true);

select pg_temp.como('00000000-0000-0000-0000-0000000f2b02');
set local role authenticated;
select throws_ok($$select public.decidir_ajuste(current_setting('t.ajuste')::bigint, true)$$, '22023', null,
                 'a direção de outra escola não decide o trecho');
reset role;

select pg_temp.como('00000000-0000-0000-0000-0000000f2b01');
set local role authenticated;
select lives_ok($$select public.decidir_ajuste(current_setting('t.ajuste')::bigint, true)$$,
                'a direção da escola do trecho aprova o ajuste');
reset role;

select is((select trabalhado_min from public.presencas
            where oficineiro_id = '00000000-0000-0000-0000-0000000f2a01' and data = '2026-12-09'), 240,
          'o trecho aprovado cria o dia com as horas do trecho');
select is((select ajustado from public.presenca_trechos t join public.presencas p on p.id = t.presenca_id
            where p.oficineiro_id = '00000000-0000-0000-0000-0000000f2a01' and p.data = '2026-12-09'), true,
          'o trecho criado pelo ajuste fica marcado como ajustado');

select pg_temp.como('00000000-0000-0000-0000-0000000f2a01');
set local role authenticated;
select throws_ok($$select public.solicitar_ajuste_trecho('esquecimento', '2026-12-09', current_setting('t.esc_b')::smallint, null,
                                                         '11:00', '13:00', 'esqueci de marcar')$$,
                 '22023', null, 'trecho sobreposto a outro é recusado');
select throws_ok($$select public.solicitar_ajuste_trecho('esquecimento', '2026-12-09', current_setting('t.esc_b')::smallint, null,
                                                         '12:30', '18:00', 'esqueci de marcar')$$,
                 '22023', null, 'trecho que passa de 8 horas no dia é recusado');
select lives_ok($$select public.solicitar_ajuste_trecho('esquecimento', '2026-12-09', current_setting('t.esc_b')::smallint, null,
                                                        '13:00', '15:00', 'esqueci de marcar')$$,
                'outro trecho no mesmo dia é aceito depois da decisão do anterior');
select is((select count(*)::int from public.ajustes_presenca()), 2, 'o oficineiro vê as duas solicitações');
reset role;

select * from finish();
rollback;
