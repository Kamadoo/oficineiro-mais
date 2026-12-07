begin;
create extension if not exists pgtap with schema extensions;
select plan(6);

insert into public.jornada_parametros (id) values (1) on conflict (id) do nothing;

select is((select regua_utilizacao from public.jornada_parametros), 70::smallint, 'régua de utilização padrão de 70%');
select is((select regua_engajados_alunos from public.jornada_parametros), 50::smallint, 'régua de engajados dos alunos padrão de 50%');
select is((select regua_engajados_professores from public.jornada_parametros), 30::smallint,
          'régua de engajados de professores e servidores padrão de 30%');
select throws_ok($$ update public.jornada_parametros set regua_utilizacao = 20 $$, '23514', null,
                 'régua de utilização abaixo de 25% é recusada');
select throws_ok($$ update public.jornada_parametros set regua_engajados_alunos = 101 $$, '23514', null,
                 'régua de engajados acima de 100% é recusada');
select ok(not has_column_privilege('authenticated', 'public.jornada_parametros', 'regua_utilizacao', 'UPDATE'),
          'usuário logado não altera as réguas');

select * from finish();
rollback;
