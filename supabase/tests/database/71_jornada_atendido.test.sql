begin;
create extension if not exists pgtap with schema extensions;
select plan(14);

insert into public.carteiras values ('JA1', 'JA1 - Teste') on conflict do nothing;
insert into public.escolas (sigla, nome, carteira_id) values ('Jaa', 'Jaa - Escola Atendido', 'JA1');
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000c1b01', 'ja.admin@exemplo.test'),
  ('00000000-0000-0000-0000-0000000c1b02', 'ja.gerente@exemplo.test'),
  ('00000000-0000-0000-0000-0000000c1b03', 'ja.analista@exemplo.test');
insert into public.perfis (id, nome, papel, escola_id, carteira_id, trocar_senha) values
  ('00000000-0000-0000-0000-0000000c1b01', 'Admin Atend', 'administrador', null, null, false),
  ('00000000-0000-0000-0000-0000000c1b02', 'Gerente Atend', 'gerente', null, null, false),
  ('00000000-0000-0000-0000-0000000c1b03', 'Analista Atend', 'analista', null, 'JA1', false);

create function pg_temp.como(p_uid text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
grant execute on function pg_temp.como(text) to authenticated;
create function pg_temp.pessoas() returns jsonb language sql as $$
  select jsonb_build_array(
    jsonb_build_object('h', encode(extensions.digest('ja.prof', 'sha256'), 'hex'), 'nome', 'Professor Atend', 'tipo', 'P',
                       'escola', (select id from public.escolas where sigla = 'Jaa'), 'carteira', 'JA1'),
    jsonb_build_object('h', encode(extensions.digest('ja.serv', 'sha256'), 'hex'), 'nome', 'Servidor Atend', 'tipo', 'S',
                       'escola', (select id from public.escolas where sigla = 'Jaa'), 'carteira', 'JA1')
  );
$$;
grant execute on function pg_temp.pessoas() to authenticated;
create function pg_temp.pessoa(p_nome text) returns bigint language sql as $$
  select id from public.jornada_pessoas where nome = p_nome order by base_ref desc limit 1;
$$;
grant execute on function pg_temp.pessoa(text) to authenticated;
create function pg_temp.situacao(p_nome text, p_base date) returns text language sql as $$
  select coalesce(situacao, '-') from public.jornada_pessoas where nome = p_nome and base_ref = p_base;
$$;
create function pg_temp.base(p_dias int) returns date language sql as $$ select current_date - 30 + p_dias $$;
grant execute on function pg_temp.base(int) to authenticated;

set local role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000c1b01');
select is(public.carregar_base_acessos(pg_temp.base(0), null, pg_temp.pessoas()) ->> 'pessoas', '2', 'base carregada');

select pg_temp.como('00000000-0000-0000-0000-0000000c1b03');
select ok(public.tratar_usuario(pg_temp.pessoa('Professor Atend'), 'atendido') > 0,
          'analista marca atendido sem observação');
select throws_ok($$ select public.tratar_usuario(pg_temp.pessoa('Professor Atend'), 'atendido') $$,
                 '22023', 'este usuário já foi marcado como atendido', 'atendido não é marcado duas vezes');
select is((select status || ':' || coalesce(observacao, '-') from public.jornada_tratativas where acao = 'atendido'), 'atendido:-',
          'tratativa de atendido gravada sem observação');
select ok(public.tratar_usuario(pg_temp.pessoa('Servidor Atend'), 'atendido', null, 'apresentada a plataforma') > 0,
          'analista marca atendido com observação');
select ok(public.tratar_usuario(pg_temp.pessoa('Servidor Atend'), 'saiu', null, 'pediu exoneração') > 0,
          'usuário atendido ainda pode ser marcado como saída');
reset role;
select is(pg_temp.situacao('Professor Atend', pg_temp.base(0)), 'atendido', 'atendido fica marcado na base');
select is(pg_temp.situacao('Servidor Atend', pg_temp.base(0)), 'pend_desat', 'a marcação mais recente prevalece');
select is((select count(*)::int from public.jornada_tratativas where acao = 'atendido' and status in ('pend_desat', 'em_analise')), 0,
          'atendido não vai para a decisão do gerente');

set local role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000c1b01');
select is(public.carregar_base_acessos(pg_temp.base(13), null, pg_temp.pessoas()) ->> 'pessoas', '2', 'carga dentro do prazo');
select is(public.carregar_base_acessos(pg_temp.base(14), null, pg_temp.pessoas()) ->> 'pessoas', '2', 'carga depois do prazo');
reset role;
select is(pg_temp.situacao('Professor Atend', pg_temp.base(13)), 'atendido', 'atendido continua fora da lista dentro do prazo');
select is(pg_temp.situacao('Professor Atend', pg_temp.base(14)), '-', 'sem uso depois do prazo, o usuário volta para a lista');

set local role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000c1b03');
select ok(public.tratar_usuario(pg_temp.pessoa('Professor Atend'), 'atendido') > 0,
          'depois do prazo o usuário pode ser marcado como atendido de novo');
reset role;

select * from finish();
rollback;
