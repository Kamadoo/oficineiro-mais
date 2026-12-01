begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

create or replace function privado.hoje() returns date language sql stable set search_path = ''
  as $$ select coalesce(nullif(current_setting('t.hoje', true), '')::date, (now() at time zone 'America/Sao_Paulo')::date) $$;
select set_config('t.hoje', '2026-10-21', true);

insert into public.carteiras values ('CS1', 'CS1 - Teste'), ('CS2', 'CS2 - Teste') on conflict do nothing;
insert into public.carteiras values ('AT1', 'AT1 - Teste') on conflict do nothing;
insert into public.escolas (sigla, nome, carteira_id, latitude, longitude, raio_m)
values ('Aaa', 'Aaa - Escola A', 'CS1', -20.0, -43.8, 150), ('Bbb', 'Bbb - Escola B', 'CS2', -19.9, -43.9, 150);
insert into public.escolas (sigla, nome, carteira_id, latitude, longitude, raio_m, comum_aos_analistas)
values ('SEMED', 'Secretaria Municipal de Educação', 'AT1', -19.98, -43.85, 150, true);
insert into auth.users (id, email, encrypted_password) values
  ('00000000-0000-0000-0000-0000000000a1', 'ge@exemplo.test', 'hash'),
  ('00000000-0000-0000-0000-0000000000b1', 'an1@exemplo.test', 'hash'),
  ('00000000-0000-0000-0000-0000000000b2', 'an2@exemplo.test', 'hash'),
  ('00000000-0000-0000-0000-0000000000d1', 'di@exemplo.test', 'hash');
insert into public.perfis (id, nome, papel, usuario, trocar_senha) values
  ('00000000-0000-0000-0000-0000000000a1', 'Gerente', 'gerente', 'ge.x', false);
insert into public.perfis (id, nome, papel, carteira_id, usuario, trocar_senha) values
  ('00000000-0000-0000-0000-0000000000b1', 'Analista Um', 'analista', 'CS1', 'an.um', false),
  ('00000000-0000-0000-0000-0000000000b2', 'Analista Dois', 'analista', 'CS2', 'an.dois', false);
insert into public.perfis (id, nome, papel, escola_id, usuario, trocar_senha) values
  ('00000000-0000-0000-0000-0000000000d1', 'Direção', 'direcao', (select id from public.escolas where sigla = 'Aaa'), 'di.x', false);

create function pg_temp.como(p_uid text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
grant execute on function pg_temp.como(text) to authenticated;
create function pg_temp.esc(p_sig text) returns smallint language sql security definer as $$ select id from public.escolas where sigla = p_sig $$;
grant execute on function pg_temp.esc(text) to authenticated;

select is((select comum_aos_analistas from public.escolas where sigla = 'Aaa'), false, 'escola nova não é comum aos analistas');

select pg_temp.como('00000000-0000-0000-0000-0000000000a1');
set local role authenticated;
select lives_ok($$select public.agendar_visita('00000000-0000-0000-0000-0000000000b1', pg_temp.esc('SEMED'), '2026-10-22', '08:00', 'gerencia')$$,
                'gerente agenda visita na Semed para analista de outra carteira');
select throws_ok($$select public.agendar_visita('00000000-0000-0000-0000-0000000000b1', pg_temp.esc('Bbb'), '2026-10-22', '08:00', 'gerencia')$$,
                 '22023', 'esta escola não é da carteira deste analista', 'gerente segue barrado em escola de outra carteira');
reset role;

select pg_temp.como('00000000-0000-0000-0000-0000000000b1');
set local role authenticated;
select ok(privado.ve_escola(pg_temp.esc('SEMED')), 'analista da CS1 alcança a Semed');
select ok(not privado.ve_escola(pg_temp.esc('Bbb')), 'analista da CS1 não alcança escola da CS2');
select is((select nome from public.escolas where sigla = 'SEMED'), 'Secretaria Municipal de Educação', 'analista vê a unidade da SEMED pelo nome');
select lives_ok($$select public.presenca_analista('inicio', pg_temp.esc('SEMED'), -19.98, -43.85)$$, 'analista inicia presença na Semed');
select lives_ok($$select public.presenca_analista('fim', null, -19.98, -43.85)$$, 'analista encerra presença na Semed');
select throws_ok($$select public.presenca_analista('inicio', pg_temp.esc('Bbb'), -19.9, -43.9)$$, '22023',
                 'esta escola não é da sua carteira', 'presença em escola de outra carteira segue recusada');
select lives_ok($$select public.agendar_minha_visita(pg_temp.esc('SEMED'), '2026-10-23', '09:00', 'analista')$$, 'analista agenda a própria visita na Semed');
select lives_ok($$select public.registrar_visita(jsonb_build_object('escola', pg_temp.esc('SEMED'), 'data', '2026-10-21', 'tipo', 'Suporte',
                 'observacao', 'Atendimento na Secretaria com a equipe pedagógica'))$$, 'analista registra visita na Semed');
select is((select count(*)::int from public.visitas where escola_id = pg_temp.esc('SEMED')), 1, 'analista lê a própria visita na Semed');
reset role;

select pg_temp.como('00000000-0000-0000-0000-0000000000b2');
set local role authenticated;
select ok(privado.ve_escola(pg_temp.esc('SEMED')), 'analista da CS2 também alcança a Semed');
reset role;

select pg_temp.como('00000000-0000-0000-0000-0000000000d1');
set local role authenticated;
select ok(not privado.ve_escola(pg_temp.esc('SEMED')), 'direção de escola não alcança a Semed');
reset role;

select * from finish();
rollback;
