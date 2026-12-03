begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

create or replace function privado.hoje() returns date language sql stable set search_path = ''
  as $$ select coalesce(nullif(current_setting('t.hoje', true), '')::date, (now() at time zone 'America/Sao_Paulo')::date) $$;
select set_config('t.hoje', '2026-10-21', true);

insert into public.carteiras values ('CS1', 'CS1 - Teste');
insert into public.escolas (sigla, nome, carteira_id, latitude, longitude, raio_m)
values ('Aaa', 'Aaa - Escola A', 'CS1', -20.0, -43.8, 150);
insert into auth.users (id, email, encrypted_password) values
  ('00000000-0000-0000-0000-0000000000b1', 'an1@exemplo.test', 'hash'),
  ('00000000-0000-0000-0000-0000000000b2', 'an2@exemplo.test', 'hash');
insert into public.perfis (id, nome, papel, carteira_id, usuario, trocar_senha) values
  ('00000000-0000-0000-0000-0000000000b1', 'Analista Um', 'analista', 'CS1', 'an.um', false),
  ('00000000-0000-0000-0000-0000000000b2', 'Analista Dois', 'analista', 'CS1', 'an.dois', false);

create function pg_temp.como(p_uid text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
grant execute on function pg_temp.como(text) to authenticated;
create function pg_temp.visita(p_extra jsonb) returns jsonb language sql security definer as $$
  select jsonb_build_object('escola', (select id from public.escolas where sigla = 'Aaa'), 'data', '2026-10-21',
                            'tipo', 'Suporte', 'observacao', 'Atendimento aos professores na sala de informática') || p_extra
$$;
grant execute on function pg_temp.visita(jsonb) to authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000000b1');
set local role authenticated;

select lives_ok($$select public.registrar_visita(pg_temp.visita(jsonb_build_object('subtipo', 'Com professores',
                 'professores', jsonb_build_array(jsonb_build_object('nome', '  Professora   Exemplo ', 'descricao', ' Dúvida no acesso '),
                                                  jsonb_build_object('nome', 'Professor Teste', 'descricao', ''),
                                                  jsonb_build_object('nome', '', 'descricao', '')))))$$,
                'registra a visita com professores atendidos');
select is((select professores_atendidos from public.visitas where subtipo = 'Com professores'),
          '[{"nome": "Professora Exemplo", "descricao": "Dúvida no acesso"}, {"nome": "Professor Teste"}]'::jsonb,
          'nomes e descrições limpos, linhas vazias ignoradas e descrição opcional');
select lives_ok($$select public.registrar_visita(pg_temp.visita(jsonb_build_object('subtipo', 'Sem professores')))$$,
                'registra a visita sem a lista');
select is((select professores_atendidos from public.visitas where subtipo = 'Sem professores'), null, 'sem a lista fica vazio');
select throws_ok($$select public.registrar_visita(pg_temp.visita(jsonb_build_object('subtipo', 'Repetido',
                 'professores', jsonb_build_array(jsonb_build_object('nome', 'Professor Teste'), jsonb_build_object('nome', 'professor teste')))))$$,
                 '22023', 'professor repetido na lista', 'recusa professor repetido');
select throws_ok($$select public.registrar_visita(pg_temp.visita(jsonb_build_object('subtipo', 'Sem nome',
                 'professores', jsonb_build_array(jsonb_build_object('nome', ' ', 'descricao', 'Só a descrição')))))$$,
                 '22023', 'informe o nome do professor atendido', 'descrição sem nome é recusada');
select throws_ok($$select public.registrar_visita(pg_temp.visita(jsonb_build_object('subtipo', 'Texto',
                 'professores', 'Professor Teste')))$$, '22023', 'lista de professores inválida', 'a lista precisa ser lista');
select throws_ok($$select public.registrar_visita(pg_temp.visita(jsonb_build_object('subtipo', 'Muitos',
                 'professores', (select jsonb_agg(jsonb_build_object('nome', 'Professor ' || n)) from generate_series(1, 31) n))))$$,
                 '22023', 'informe no máximo 30 professores por visita', 'no máximo 30 professores');
select throws_ok($$select public.registrar_visita(pg_temp.visita(jsonb_build_object('subtipo', 'Longa',
                 'professores', jsonb_build_array(jsonb_build_object('nome', 'Professor Teste', 'descricao', repeat('x', 501))))))$$,
                 '22023', 'descrição do atendimento com até 500 caracteres', 'descrição até 500 caracteres');
select is((select count(*)::int from public.visitas), 2, 'visitas recusadas não ficam gravadas');

select lives_ok($$select public.editar_visita((select id from public.visitas where subtipo = 'Com professores'),
                 pg_temp.visita(jsonb_build_object('subtipo', 'Com professores',
                 'professores', jsonb_build_array(jsonb_build_object('nome', 'Professor Novo')))))$$, 'corrige a lista de professores');
select is((select professores_atendidos from public.visitas where subtipo = 'Com professores'),
          '[{"nome": "Professor Novo"}]'::jsonb, 'correção troca a lista');
select pg_temp.como('00000000-0000-0000-0000-0000000000b2');
select throws_ok($$select privado.gravar_professores_visita((select id from public.visitas where subtipo = 'Com professores' limit 1),
                 jsonb_build_object('professores', jsonb_build_array(jsonb_build_object('nome', 'Outro'))))$$,
                 '22023', 'visita não encontrada', 'outro analista não altera os professores da visita');
reset role;

select is((select h.antes -> 'professores_atendidos' from public.visitas_historico h
            join public.visitas v on v.id = h.visita_id where v.subtipo = 'Com professores'),
          '[{"nome": "Professora Exemplo", "descricao": "Dúvida no acesso"}, {"nome": "Professor Teste"}]'::jsonb,
          'o histórico da correção guarda a lista anterior');

select * from finish();
rollback;
