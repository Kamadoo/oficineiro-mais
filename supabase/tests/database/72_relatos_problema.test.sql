begin;
create extension if not exists pgtap with schema extensions;
select plan(24);

insert into public.carteiras values ('RP1', 'RP1 - Teste') on conflict do nothing;
insert into auth.users (id, email) values
  ('00000000-0000-0000-0000-0000000d1a01', 'rp.admin@exemplo.test'),
  ('00000000-0000-0000-0000-0000000d1a02', 'rp.analista@exemplo.test'),
  ('00000000-0000-0000-0000-0000000d1a03', 'rp.gerente@exemplo.test');
insert into public.perfis (id, nome, papel, escola_id, carteira_id, trocar_senha) values
  ('00000000-0000-0000-0000-0000000d1a01', 'Admin Relato', 'administrador', null, null, false),
  ('00000000-0000-0000-0000-0000000d1a02', 'Analista Relato', 'analista', null, 'RP1', false),
  ('00000000-0000-0000-0000-0000000d1a03', 'Gerente Relato', 'gerente', null, null, false);

create function pg_temp.como(p_uid text) returns void language sql as $$
  select set_config('request.jwt.claims', json_build_object('sub', p_uid, 'role', 'authenticated', 'aal', 'aal2')::text, true);
$$;
grant execute on function pg_temp.como(text) to authenticated;
create function pg_temp.anexos(p_n int, p_tipo text default 'image/png', p_tamanho bigint default 1000) returns jsonb language sql as $$
  select coalesce(jsonb_agg(jsonb_build_object('nome', 'tela' || g || '.png', 'tipo', p_tipo, 'tamanho', p_tamanho)), '[]'::jsonb)
    from generate_series(1, p_n) g;
$$;
grant execute on function pg_temp.anexos(int, text, bigint) to authenticated;
create function pg_temp.ultimo() returns bigint language sql security definer as $$ select max(id) from public.relatos_problema $$;
grant execute on function pg_temp.ultimo() to authenticated;

select ok(not has_function_privilege('anon', 'public.criar_relato_problema(text, text, text, text, jsonb)', 'EXECUTE'),
          'visitante não relata problemas');
select ok(not has_table_privilege('authenticated', 'public.relatos_problema', 'INSERT'), 'relatos sem gravação direta');
select ok(not has_column_privilege('authenticated', 'public.relatos_problema', 'autor_id', 'SELECT'),
          'identificador do autor não é lido pelo site');

set local role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000d1a02');
select throws_ok($$ select public.criar_relato_problema('curto', 'Início', null, null, pg_temp.anexos(1)) $$,
                 '22023', 'descreva o problema com pelo menos 10 caracteres', 'descrição curta recusada');
select throws_ok($$ select public.criar_relato_problema('A tela não carrega a lista', 'Início', null, null, '[]'::jsonb) $$,
                 '22023', 'anexe de 1 a 3 fotos ou vídeos', 'relato sem anexo recusado');
select throws_ok($$ select public.criar_relato_problema('A tela não carrega a lista', 'Início', null, null, pg_temp.anexos(4)) $$,
                 '22023', 'anexe de 1 a 3 fotos ou vídeos', 'mais de três anexos recusados');
select throws_ok($$ select public.criar_relato_problema('A tela não carrega a lista', 'Início', null, null,
                                                         pg_temp.anexos(1, 'application/pdf')) $$,
                 '22023', null, 'tipo de arquivo fora da lista recusado');
select throws_ok($$ select public.criar_relato_problema('A tela não carrega a lista', 'Início', null, null,
                                                         pg_temp.anexos(1, 'video/mp4', 52428801)) $$,
                 '22023', 'anexo 1: o arquivo deve ter até 50 MB', 'arquivo acima de 50 MB recusado');
select is(jsonb_array_length(public.criar_relato_problema(E'A lista some ao trocar de aba.\nAcontece sempre.', 'Jornada',
                                                          'Chrome', '2.0.0', pg_temp.anexos(2)) -> 'caminhos'), 2,
          'analista relata com dois anexos');
select ok((select bool_and(c like '00000000-0000-0000-0000-0000000d1a02/%')
             from jsonb_array_elements_text(public.criar_relato_problema('Botão de salvar não responde', 'Agenda', null, null,
                                                                         pg_temp.anexos(1, 'video/quicktime')) -> 'caminhos') c),
          'caminho do anexo começa pelo autor');
select ok(privado.pode_enviar_anexo('00000000-0000-0000-0000-0000000d1a02/' || pg_temp.ultimo() || '/1.mov'),
          'autor pode enviar o anexo do relato em andamento');

select pg_temp.como('00000000-0000-0000-0000-0000000d1a03');
select ok(not privado.pode_enviar_anexo('00000000-0000-0000-0000-0000000d1a02/' || pg_temp.ultimo() || '/1.mov'),
          'outra pessoa não envia anexo no relato alheio');
select throws_ok(format('select public.confirmar_relato_problema(%s)', pg_temp.ultimo()), '22023', 'relato não encontrado',
                 'outra pessoa não confirma o relato alheio');

select pg_temp.como('00000000-0000-0000-0000-0000000d1a01');
select is((select count(*)::int from public.relatos_problema), 0, 'relato em envio não aparece para o administrador');

reset role;
do $$
begin
  if to_regclass('storage.objects') is not null then
    execute 'insert into storage.objects (bucket_id, name) select ''relatos-problema'', caminho from public.relatos_problema_anexos where relato_id = (select max(id) from public.relatos_problema)';
  end if;
end;
$$;
set local role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000d1a02');
select lives_ok(format('select public.confirmar_relato_problema(%s)', pg_temp.ultimo()), 'autor confirma o envio');
select is((select count(*)::int from public.relatos_problema), 0, 'analista não lê relatos');
select throws_ok(format('select public.mudar_relato_problema(%s, %L)', pg_temp.ultimo(), 'resolvido'), '42501', null,
                 'analista não muda a situação do relato');

select pg_temp.como('00000000-0000-0000-0000-0000000d1a01');
select is((select estado || ' ' || papel || ' ' || tela from public.relatos_problema), 'novo analista Agenda',
          'administrador vê o relato confirmado com perfil e tela');
select lives_ok(format('select public.mudar_relato_problema(%s, %L, %L)', pg_temp.ultimo(), 'em_analise', 'reproduzido'),
                'administrador marca em análise');
select is((select count(*)::int from public.anexos_vencidos()), 0, 'nenhum anexo vencido logo após o envio');
reset role;
update public.relatos_problema set criado_em = now() - interval '91 days';
set local role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000d1a01');
select is((select count(*)::int from public.anexos_vencidos()), 3, 'anexos com mais de 90 dias, e de envio abandonado, vencem');
select is(public.marcar_anexos_apagados((select array_agg(id) from public.anexos_vencidos())), 3, 'administrador marca anexos apagados');
select is((select count(*)::int from public.anexos_vencidos()), 0, 'anexos apagados saem da lista de vencidos');

reset role;
insert into public.relatos_problema (autor_id, autor_nome, papel, descricao, estado)
select '00000000-0000-0000-0000-0000000d1a03', 'Gerente Relato', 'gerente', 'relato de teste ' || g, 'novo'
  from generate_series(1, 10) g;
set local role authenticated;
select pg_temp.como('00000000-0000-0000-0000-0000000d1a03');
select throws_ok($$ select public.criar_relato_problema('Mais um problema na tela', 'Início', null, null, pg_temp.anexos(1)) $$,
                 '22023', 'limite de 10 relatos por dia atingido', 'limite diário de relatos');
reset role;

select * from finish();
rollback;
