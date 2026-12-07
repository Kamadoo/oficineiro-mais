alter table public.jornada_parametros
  add column if not exists regua_utilizacao smallint not null default 70 check (regua_utilizacao between 25 and 100),
  add column if not exists regua_engajados_alunos smallint not null default 50 check (regua_engajados_alunos between 5 and 100),
  add column if not exists regua_engajados_professores smallint not null default 30
    check (regua_engajados_professores between 5 and 100);
