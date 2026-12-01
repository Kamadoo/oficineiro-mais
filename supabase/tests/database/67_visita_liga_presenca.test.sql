begin;
create extension if not exists pgtap with schema extensions;
select plan(12);

create or replace function privado.hoje() returns date language sql stable set search_path = ''
  as $$ select coalesce(nullif(current_setting('t.hoje', true), '')::date, (now() at time zone 'America/Sao_Paulo')::date) $$;
select set_config('t.hoje', (now() at time zone 'America/Sao_Paulo')::date::text, true);

insert into public.carteiras values ('CS1', 'CS1 - Teste');
insert into public.escolas (sigla, nome, carteira_id, latitude, longitude, raio_m)
values ('Aaa', 'Aaa - Escola A', 'CS1', -20.0, -43.8, 150), ('Ddd', 'Ddd - Escola D', 'CS1', -20.1, -43.9, 150);
insert into auth.users (id, email, encrypted_password) values
  ('00000000-0000-0000-0000-0000000000b1', 'an1@exemplo.test', 'hash');
insert into public.perfis (id, nome, papel, carteira_id, usuario, trocar_senha) values
  ('00000000-0000-0000-0000-0000000000b1', 'Analista Um', 'analista', 'CS1', 'an.um', false);

create function pg_temp.como(p_uid text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
grant execute on function pg_temp.como(text) to authenticated;
create function pg_temp.esc(p_sig text) returns smallint language sql security definer as $$ select id from public.escolas where sigla = p_sig $$;
grant execute on function pg_temp.esc(text) to authenticated;
create function pg_temp.visita(p_sig text, p_extra jsonb default '{}') returns jsonb language sql as $$
  select jsonb_build_object('escola', pg_temp.esc(p_sig), 'data', privado.hoje(), 'tipo', 'Suporte',
                            'observacao', 'Atendimento na escola com a equipe') || p_extra
$$;
grant execute on function pg_temp.visita(text, jsonb) to authenticated;
create function pg_temp.presenca_da_visita(p_id bigint) returns bigint language sql security definer as $$
  select presenca_id from public.visitas where id = p_id
$$;
grant execute on function pg_temp.presenca_da_visita(bigint) to authenticated;
create table pg_temp.ids (nome text primary key, id bigint);
grant all on pg_temp.ids to authenticated;

select pg_temp.como('00000000-0000-0000-0000-0000000000b1');
set local role authenticated;

select lives_ok($$insert into pg_temp.ids select 'p1', (public.presenca_analista('inicio', pg_temp.esc('Aaa'), -20.0, -43.8) ->> 'id')::bigint$$,
                'inicia a presença no notebook');
select lives_ok($$insert into pg_temp.ids select 'v1', public.registrar_visita(pg_temp.visita('Aaa'))$$,
                'registra a visita com a presença ainda aberta, sem informar a presença');
select is(pg_temp.presenca_da_visita((select id from pg_temp.ids where nome = 'v1')), (select id from pg_temp.ids where nome = 'p1'),
          'visita ligada à presença aberta da mesma escola e data');
select lives_ok($$select public.presenca_analista('fim', null, -20.0, -43.8)$$, 'encerra a presença em outro aparelho');
select is(pg_temp.presenca_da_visita((select id from pg_temp.ids where nome = 'v1')), (select id from pg_temp.ids where nome = 'p1'),
          'a ligação continua depois de encerrar');
select throws_ok($$select public.registrar_visita(pg_temp.visita('Aaa', jsonb_build_object('presenca_id', (select id from pg_temp.ids where nome = 'p1'))))$$,
                 '22023', 'esta presença já tem visita registrada', 'não duplica a visita pela presença já ligada');
select lives_ok($$insert into pg_temp.ids select 'v2', public.registrar_visita(pg_temp.visita('Aaa'))$$,
                'segunda visita no mesmo dia sem presença livre');
select is(pg_temp.presenca_da_visita((select id from pg_temp.ids where nome = 'v2')), null::bigint,
          'sem presença livre a visita fica sem ligação');

select lives_ok($$insert into pg_temp.ids select 'v3', public.registrar_visita(pg_temp.visita('Ddd'))$$,
                'registra a visita antes de iniciar a presença');
select lives_ok($$insert into pg_temp.ids select 'p3', (public.presenca_analista('inicio', pg_temp.esc('Ddd'), -20.1, -43.9) ->> 'id')::bigint$$,
                'inicia a presença depois da visita');
select is(pg_temp.presenca_da_visita((select id from pg_temp.ids where nome = 'v3')), (select id from pg_temp.ids where nome = 'p3'),
          'a presença iniciada depois liga a visita já registrada');
select is(pg_temp.presenca_da_visita((select id from pg_temp.ids where nome = 'v2')), null::bigint,
          'a presença de outra escola não pega a visita da escola anterior');

reset role;
select * from finish();
rollback;
