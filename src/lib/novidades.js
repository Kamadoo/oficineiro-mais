window.FSM_NOVIDADES =
  window.FSM_NOVIDADES ||
  (() => {
    const TODOS = ['administrador', 'gerente', 'coordenador', 'analista', 'direcao', 'oficineiro'];
    const ABAIXO = {
      administrador: TODOS,
      gerente: ['gerente', 'coordenador', 'analista', 'direcao', 'oficineiro'],
      coordenador: ['coordenador', 'analista', 'direcao', 'oficineiro'],
      analista: ['analista', 'oficineiro'],
      direcao: ['direcao'],
      oficineiro: ['oficineiro']
    };
    const NOMES = {
      administrador: 'Administrador',
      gerente: 'Gerente',
      coordenador: 'Coordenador',
      analista: 'Analista',
      direcao: 'Direção',
      oficineiro: 'Oficineiro'
    };
    const LISTA = [
      {
        id: 1,
        data: '2026-11-13',
        perfis: ['oficineiro'],
        texto: 'A presença pode ser marcada mesmo sem internet: ela fica guardada e é enviada quando a conexão volta.'
      },
      {
        id: 2,
        data: '2026-11-13',
        perfis: TODOS,
        texto: 'Em Configurações, o Guia rápido mostra o passo a passo das tarefas do seu perfil.'
      },
      {
        id: 3,
        data: '2026-11-13',
        perfis: ['gerente'],
        texto:
          'As agendas mostram o nome da escola e a solução de cada aula, com legenda e exportação para Excel; a agenda dos oficineiros fica na tela Oficineiros.'
      },
      {
        id: 4,
        data: '2026-11-13',
        perfis: ['coordenador'],
        texto: 'Atividades e Produtividade mostram o nome completo da escola, e não só a sigla.'
      },
      {
        id: 5,
        data: '2026-11-14',
        perfis: ['coordenador', 'direcao'],
        texto: 'As presenças marcadas sem internet aparecem identificadas, para facilitar a conferência.'
      },
      {
        id: 6,
        data: '2026-11-14',
        perfis: ['oficineiro'],
        texto: 'No Relatório, o botão Justificar leva direto à Presença do dia a justificar.'
      },
      {
        id: 7,
        data: '2026-11-14',
        perfis: ['oficineiro'],
        texto: 'Os documentos do mês trazem um código no rodapé, que permite conferir no site se são verdadeiros.'
      },
      {
        id: 8,
        data: '2026-11-16',
        perfis: TODOS,
        texto:
          'Na entrada, a opção "Esqueceu sua senha?" envia um código ao e-mail institucional para você criar uma senha nova.'
      },
      {
        id: 9,
        data: '2026-11-16',
        perfis: ['oficineiro'],
        texto:
          'Na Grade de Atividades, o campo Ano mostra todos os anos, do 1º período ao 9º ano, e as turmas de A a H.'
      },
      {
        id: 10,
        data: '2026-11-17',
        perfis: ['analista'],
        texto: 'O registro de visita aceita várias turmas de uma vez.'
      },
      {
        id: 11,
        data: '2026-11-17',
        perfis: ['analista', 'gerente'],
        texto:
          'A Jornada do Usuário foi renovada: situação de cada escola, sugestões de visita com "Aceitar e agendar" e a agenda da semana.'
      },
      {
        id: 12,
        data: '2026-11-23',
        perfis: TODOS,
        texto:
          'A entrada fica válida por até 26 horas, e a mensagem de senha fraca ficou mais clara: basta escolher outra.'
      },
      {
        id: 13,
        data: '2026-11-23',
        perfis: ['administrador'],
        texto: 'Nova aba para enviar por e-mail os convites de primeiro acesso.'
      },
      {
        id: 14,
        data: '2026-11-23',
        perfis: ['analista', 'gerente'],
        texto:
          'Jornada no mês da leitura: aulas previstas e realizadas da carteira, visita sugerida por dia e telas bem mais rápidas.'
      },
      {
        id: 15,
        data: '2026-11-24',
        perfis: ['analista', 'gerente'],
        texto:
          'Jornada: o analista aponta no detalhe da escola os usuários que precisam de tratativa, e o gerente acompanha tudo na aba Tratativas.'
      },
      {
        id: 16,
        data: '2026-11-24',
        perfis: ['analista', 'gerente'],
        texto: 'Jornada: novas abas Escolas e Mediadores, com ranking por usuários engajados.'
      },
      {
        id: 17,
        data: '2026-11-24',
        perfis: ['administrador'],
        texto:
          'Jornada: parâmetros de aulas e a carga diária da base de acessos ficam reunidos no perfil do Administrador.'
      },
      {
        id: 18,
        data: '2026-11-25',
        perfis: ['administrador'],
        texto:
          'A base de acessos aceita a planilha baixada direto do B.I., sem ajustes, e reconhece a escola pelo nome mesmo quando escrito de outro jeito.'
      },
      {
        id: 19,
        data: '2026-11-25',
        perfis: TODOS,
        texto: 'Corrigida a tela em branco que podia aparecer logo depois de uma atualização do site.'
      },
      {
        id: 20,
        data: '2026-11-25',
        perfis: ['gerente'],
        texto:
          'No onboarding, o CPF da OS é lido corretamente, inclusive quando a planilha apaga o zero do início; essas linhas não são mais recusadas.'
      },
      {
        id: 21,
        data: '2026-11-25',
        perfis: ['gerente', 'coordenador', 'administrador'],
        texto:
          'Ao criar uma conta, você escolhe se o convite de primeiro acesso já sai por e-mail; a escolha é obrigatória.'
      },
      {
        id: 27,
        data: '2026-11-27',
        perfis: ['oficineiro', 'gerente', 'coordenador', 'administrador'],
        texto:
          'Novo cargo Oficineiro, do tempo integral, com Presença na Escola e Relatório Geral. O de Inclusão Digital fica com Minecraft e Outro no tempo integral e ganha Eduminers na formação.'
      },
      {
        id: 29,
        data: '2026-12-01',
        perfis: ['analista', 'gerente'],
        texto: 'A SEMED aparece para todos os analistas na presença, no registro e no agendamento de visitas.'
      },
      {
        id: 30,
        data: '2026-12-01',
        perfis: ['gerente'],
        texto:
          'No onboarding, as linhas de alunos da OS são importadas mesmo sem CPF; os demais cargos continuam exigindo CPF.'
      },
      {
        id: 31,
        data: '2026-12-02',
        perfis: ['oficineiro', 'direcao', 'analista', 'coordenador', 'gerente'],
        texto:
          'O oficineiro de tempo integral pode atuar em mais de uma escola: marca a chegada e a saída em cada uma, e as horas aparecem por escola na presença e no relatório.'
      },
      {
        id: 32,
        data: '2026-12-03',
        perfis: ['analista', 'gerente'],
        texto:
          'Na Jornada, os nomes de escola que abrem detalhes ficam com cara de link, e a aba Usuários permite clicar no nome para marcar saída, transferência ou licença.'
      },
      {
        id: 33,
        data: '2026-12-03',
        perfis: ['analista', 'gerente'],
        texto:
          'Na Jornada, um aviso aponta quem tem e-mail de aluno com outro perfil no B.I., para conferir antes de tratar; o perfil se corrige no cadastro do portal.'
      },
      {
        id: 34,
        data: '2026-12-03',
        perfis: ['analista'],
        texto:
          'No registro da visita, dá para marcar os professores atendidos e, se quiser, o que foi tratado com cada um.'
      },
      {
        id: 35,
        data: '2026-12-03',
        perfis: ['analista'],
        texto:
          'Esqueceu de encerrar a presença na escola? Em Início, use "Esqueci de encerrar na escola" e informe o horário de saída e o motivo.'
      },
      {
        id: 36,
        data: '2026-12-07',
        perfis: ['analista', 'gerente'],
        texto:
          'Na Jornada do Usuário, o semáforo e a utilização passam a contar sobre os implementados, o estágio Baixo uso deixa de existir e a evolução mensal mostra os últimos 6 meses.'
      },
      {
        id: 37,
        data: '2026-12-07',
        perfis: ['gerente'],
        texto:
          'Novo ranking das escolas na Visão geral da Jornada, com utilização e engajados no mês, filtro por perfil e tabela.'
      },
      {
        id: 38,
        data: '2026-12-07',
        perfis: ['analista', 'gerente'],
        texto:
          'Na Jornada do Usuário, a régua de engajados passa a ser por perfil: 50% para alunos e 30% para professores e servidores.'
      },
      {
        id: 39,
        data: '2026-12-07',
        perfis: ['gerente'],
        texto:
          'No ranking das escolas, passe o mouse sobre a barra para ver quantidade, base e percentual, com a referência de cada escola.'
      },
      {
        id: 40,
        data: '2026-12-07',
        perfis: ['gerente'],
        texto:
          'Visita vinculada à agenda do analista agora pode ser editada: abra a visita e use Editar para mudar a data ou o horário.'
      },
      {
        id: 41,
        data: '2026-12-15',
        perfis: ['gerente', 'analista'],
        texto:
          'Na Jornada, marque o usuário como "Atendido, aguardando uso": ele sai da lista por 14 dias e volta se continuar sem uso.'
      },
      {
        id: 42,
        data: '2026-12-15',
        perfis: ['analista'],
        texto: 'No Onboarding, Desfazer baixa agora pede confirmação antes de devolver o usuário para as pendências.'
      },
      {
        id: 43,
        data: '2026-12-15',
        perfis: TODOS,
        texto:
          'Encontrou um erro? Use Reportar problema, no fim do menu lateral: descreva o que aconteceu e anexe uma foto ou um vídeo da tela.'
      }
    ];

    const ultima = () => LISTA.reduce((m, n) => Math.max(m, n.id), 0);

    const dataCurta = iso => {
      const [a, m, d] = String(iso || '').split('-');
      return d && m && a ? d + '/' + m + '/' + a : '';
    };

    const paraPerfil = (papel, vista) => {
      const alcance = ABAIXO[papel];
      if (!alcance) return [];
      const desde = Number(vista) || 0;
      return LISTA.filter(n => n.id > desde && n.perfis.some(p => alcance.indexOf(p) >= 0))
        .sort((a, b) => b.id - a.id)
        .map(n => {
          const proprio = n.perfis.indexOf(papel) >= 0;
          return {
            id: n.id,
            data: dataCurta(n.data),
            texto: n.texto,
            para: proprio
              ? ''
              : n.perfis
                  .filter(p => alcance.indexOf(p) >= 0)
                  .map(p => NOMES[p])
                  .join(', ')
          };
        });
    };

    return { lista: LISTA, ultima, paraPerfil, abaixo: ABAIXO };
  })();
