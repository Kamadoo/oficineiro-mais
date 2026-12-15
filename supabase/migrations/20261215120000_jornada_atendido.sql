alter table public.jornada_pessoas drop constraint if exists jornada_pessoas_situacao_check;
alter table public.jornada_pessoas add constraint jornada_pessoas_situacao_check
  check (situacao in ('pend_desat', 'em_analise', 'mantido', 'transferido', 'desativado', 'atendido'));

alter table public.jornada_tratativas drop constraint if exists jornada_tratativas_acao_check;
alter table public.jornada_tratativas add constraint jornada_tratativas_acao_check
  check (acao in ('saiu', 'transferido', 'licenca', 'atendido'));
alter table public.jornada_tratativas drop constraint if exists jornada_tratativas_status_check;
alter table public.jornada_tratativas add constraint jornada_tratativas_status_check
  check (status in ('pend_desat', 'em_analise', 'mantido', 'transferido', 'desativado', 'atendido'));

create or replace function privado.dias_de_atendido()
returns integer
language sql immutable set search_path = ''
as $$ select 14 $$;

create or replace function privado.aplicar_tratativas(p_login bytea default null, p_base date default null)
returns void
language plpgsql security definer set search_path = ''
as $$
begin
  if not exists (select 1 from public.jornada_tratativas t where p_login is null or t.login_hash = p_login) then
    return;
  end if;
  if exists (select 1 from public.jornada_pessoas j
              where (j.escola_origem_id is not null or j.situacao is not null)
                and (p_login is null or j.login_hash = p_login)
                and (p_base is null or j.base_ref = p_base)) then
    update public.jornada_pessoas j
       set escola_id = coalesce(j.escola_origem_id, j.escola_id),
           escola_origem_id = null,
           situacao = null
     where (j.escola_origem_id is not null or j.situacao is not null)
       and (p_login is null or j.login_hash = p_login)
       and (p_base is null or j.base_ref = p_base);
  end if;

  update public.jornada_pessoas j
     set escola_origem_id = j.escola_id,
         escola_id = t.escola_destino,
         carteira_id = coalesce((select e.carteira_id from public.escolas e where e.id = t.escola_destino), j.carteira_id),
         turma = case when j.tipo = 'A' then null else j.turma end,
         ano_escolar = case when j.tipo = 'A' then 0 else j.ano_escolar end,
         responsavel_turma = case when j.tipo = 'A' then null else j.responsavel_turma end
    from (select distinct on (x.login_hash) x.login_hash, x.escola_destino, x.base_ref
            from public.jornada_tratativas x
           where x.acao = 'transferido' and (p_login is null or x.login_hash = p_login)
           order by x.login_hash, x.criado_em desc, x.id desc) t
   where j.login_hash = t.login_hash
     and j.base_ref >= t.base_ref
     and j.escola_id is distinct from t.escola_destino
     and (p_base is null or j.base_ref = p_base);

  update public.jornada_pessoas j
     set situacao = t.status
    from (select distinct on (x.login_hash) x.login_hash, x.status, x.base_ref
            from public.jornada_tratativas x
           where p_login is null or x.login_hash = p_login
           order by x.login_hash, x.criado_em desc, x.id desc) t
   where j.login_hash = t.login_hash
     and (j.base_ref >= t.base_ref or t.status = 'desativado')
     and (t.status <> 'atendido' or j.base_ref < t.base_ref + privado.dias_de_atendido())
     and (p_base is null or j.base_ref = p_base);
end;
$$;

create or replace function privado.tratar_usuario(p_pessoa bigint, p_acao text, p_destino smallint, p_observacao text)
returns bigint
language plpgsql security definer set search_path = ''
as $$
declare
  v_papel public.papel := privado.papel_atual();
  v_obs text := nullif(btrim(regexp_replace(coalesce(p_observacao, ''), '[[:cntrl:]]+', ' ', 'g')), '');
  v_pessoa record;
  v_escola smallint;
  v_id bigint;
begin
  if not privado.acesso_ok() or v_papel is null or v_papel not in ('gerente', 'analista') then
    perform privado.negar();
  end if;
  select j.* into v_pessoa from public.jornada_pessoas j where j.id = p_pessoa;
  if v_pessoa.id is null or v_pessoa.login_hash is null then perform privado.invalido('usuário não encontrado na base'); end if;
  if v_pessoa.base_ref <> (select max(r.base_ref) from public.jornada_retratos r) then
    perform privado.invalido('use a base de acessos mais recente');
  end if;
  v_escola := v_pessoa.escola_id;
  if not (v_escola = any (coalesce(privado.escolas_da_jornada(), '{}'::smallint[]))) then perform privado.negar(); end if;
  if v_pessoa.situacao in ('pend_desat', 'em_analise', 'desativado') then
    perform privado.invalido('este usuário já está com o gerente');
  end if;
  if p_acao is null or p_acao not in ('saiu', 'transferido', 'licenca', 'atendido') then
    perform privado.invalido('situação inválida');
  end if;
  if p_acao = 'atendido' and v_pessoa.situacao = 'atendido' then
    perform privado.invalido('este usuário já foi marcado como atendido');
  end if;
  if length(v_obs) > 500 then perform privado.invalido('observação com mais de 500 caracteres'); end if;
  if p_acao = 'saiu' and (v_obs is null or length(v_obs) < 3) then perform privado.invalido('informe o motivo da saída'); end if;
  if p_acao = 'transferido' then
    if p_destino is null or not exists (select 1 from public.escolas e where e.id = p_destino) then
      perform privado.invalido('escolha a nova escola');
    end if;
    if p_destino = v_escola then perform privado.invalido('a nova escola é a escola atual'); end if;
  end if;

  insert into public.jornada_tratativas (login_hash, nome, tipo, matricula, email, acao, status, escola_origem, escola_destino,
                                         observacao, base_ref, autor_id, autor_nome, carteira_id)
  values (v_pessoa.login_hash, v_pessoa.nome, v_pessoa.tipo, v_pessoa.matricula, v_pessoa.email, p_acao,
          case p_acao when 'saiu' then 'pend_desat' when 'transferido' then 'transferido'
                      when 'atendido' then 'atendido' else 'em_analise' end,
          v_escola, case when p_acao = 'transferido' then p_destino end, v_obs, v_pessoa.base_ref,
          auth.uid(), (select p.nome from public.perfis p where p.id = auth.uid()),
          (select e.carteira_id from public.escolas e where e.id = v_escola))
  returning id into v_id;
  perform privado.aplicar_tratativas(v_pessoa.login_hash);
  perform auditoria.registrar('JORNADA_TRATATIVA', 'jornada_tratativas', v_id::text,
                              jsonb_build_object('acao', p_acao, 'escola_origem', v_escola, 'escola_destino', p_destino));
  return v_id;
end;
$$;

revoke all on function privado.aplicar_tratativas(bytea, date),
                       privado.dias_de_atendido(),
                       privado.tratar_usuario(bigint, text, smallint, text)
  from public, anon, authenticated;
grant execute on function privado.tratar_usuario(bigint, text, smallint, text) to authenticated;
