begin;
create extension if not exists pgtap with schema extensions;
select plan(10);

insert into public.carteiras values ('CS1', 'CS1 - Teste');
insert into public.escolas (sigla, nome, carteira_id, latitude, longitude, raio_m)
values ('Aaa', 'Aaa - Escola A', 'CS1', -20.0, -43.8, 150);
insert into auth.users (id, email, encrypted_password) values
  ('00000000-0000-0000-0000-0000000000b1', 'an1@exemplo.test', 'hash'),
  ('00000000-0000-0000-0000-0000000000b2', 'an2@exemplo.test', 'hash'),
  ('00000000-0000-0000-0000-0000000000b3', 'an3@exemplo.test', 'hash');
insert into public.perfis (id, nome, papel, carteira_id, usuario, trocar_senha) values
  ('00000000-0000-0000-0000-0000000000b1', 'Analista Um', 'analista', 'CS1', 'an.um', false),
  ('00000000-0000-0000-0000-0000000000b2', 'Analista Dois', 'analista', 'CS1', 'an.dois', false),
  ('00000000-0000-0000-0000-0000000000b3', 'Analista Tres', 'analista', 'CS1', 'an.tres', false);

insert into public.presencas_analista (analista_id, escola_id, data, inicio)
select '00000000-0000-0000-0000-0000000000b1', id, d, (d + time '08:00') at time zone 'America/Sao_Paulo'
  from public.escolas, (select ((now() at time zone 'America/Sao_Paulo')::date - 1) as d) x where sigla = 'Aaa';
insert into public.presencas_analista (analista_id, escola_id, data, inicio)
select '00000000-0000-0000-0000-0000000000b2', id, d, (d + time '08:00') at time zone 'America/Sao_Paulo'
  from public.escolas, (select ((now() at time zone 'America/Sao_Paulo')::date + 1) as d) x where sigla = 'Aaa';

create function pg_temp.como(p_uid text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
grant execute on function pg_temp.como(text) to authenticated;
set local role authenticated;

select pg_temp.como('00000000-0000-0000-0000-0000000000b3');
select throws_ok($$select public.encerrar_presenca_justificada('11:40', 'Esqueci de encerrar na escola')$$,
                 '22023', 'não há presença em andamento para encerrar', 'sem presença aberta não encerra');

select pg_temp.como('00000000-0000-0000-0000-0000000000b1');
select throws_ok($$select public.encerrar_presenca_justificada('11:40', ' ok ')$$,
                 '22023', 'escreva a justificativa com pelo menos 5 caracteres', 'justificativa obrigatória');
select throws_ok($$select public.encerrar_presenca_justificada(null, 'Esqueci de encerrar na escola')$$,
                 '22023', 'informe o horário em que saiu da escola', 'horário obrigatório');
select throws_ok($$select public.encerrar_presenca_justificada('07:30', 'Esqueci de encerrar na escola')$$,
                 '22023', 'o horário de saída deve ser depois da entrada', 'saída antes da entrada é recusada');
select lives_ok($$select public.encerrar_presenca_justificada('11:40', '  Esqueci   de encerrar na escola ', -20.1, -43.9)$$,
                'encerra fora da escola com horário e justificativa');
select is((select concat_ws(' | ', to_char(fim at time zone 'America/Sao_Paulo', 'HH24:MI'), conferencia, justificativa,
                            (distancia_fim_m is not null)::text)
             from public.presencas_analista where analista_id = '00000000-0000-0000-0000-0000000000b1'),
          '11:40 | Encerrada fora da escola | Esqueci de encerrar na escola | true',
          'grava o horário informado, a marca e a justificativa limpa');
select throws_ok($$select public.encerrar_presenca_justificada('12:00', 'Esqueci de encerrar na escola')$$,
                 '22023', 'não há presença em andamento para encerrar', 'não encerra de novo');

select pg_temp.como('00000000-0000-0000-0000-0000000000b2');
select throws_ok($$select public.encerrar_presenca_justificada('09:00', 'Esqueci de encerrar na escola')$$,
                 '22023', 'o horário de saída não pode ser no futuro', 'saída no futuro é recusada');

select pg_temp.como('00000000-0000-0000-0000-000000000000');
select throws_ok($$select public.encerrar_presenca_justificada('11:40', 'Esqueci de encerrar na escola')$$,
                 '42501', null, 'sem conta de analista é negado');

reset role;
select is((select count(*)::int from public.presencas_analista where analista_id = '00000000-0000-0000-0000-0000000000b2' and fim is null), 1,
          'presença de outra analista continua aberta');

select * from finish();
rollback;
