# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Conjunto de dados das matrizes de permissão (issue #742): a do Ability
# (spec/models/ability_matrix_spec.rb) e a das rotas (spec/requests/).
#
# Atravessa cada ramo de condição do Ability: professor dono e não dono, artigo
# sem dono, orientando e não orientando, item de pedido efetivado, solicitado e
# com status nulo (#909), turma do semestre corrente e de outro, candidatura
# com pendência do usuário, de outro, compartilhada e sem pendência, aluno com
# e sem matrícula aprovada, usuário com dois papéis.
#
# `build_ability_dataset` preenche:
# - @labels: { registro => rótulo }, persistidos ou em memória;
# - @users: { símbolo => User }, todos persistidos;
# - @extra_args: { registro => [[args], ...] } para `can?` com argumento extra.
module AbilityDataset
  # Os perfis das matrizes: [rótulo, usuário de @users, lançamento de nota pelo
  # professor (professor_login_can_post_grades), papel em que o usuário atua].
  # O lançamento de nota e o papel atual mudam o Ability sem mudar o usuário.
  PERFIS = [
    ["visitante", nil, nil, nil],
    ["desconhecido", :desconhecido, nil, nil],
    ["administrador", :administrador, nil, nil],
    ["coordenacao", :coordenacao, nil, nil],
    ["secretaria", :secretaria, nil, nil],
    ["professor (sem lançamento de nota)", :professor, nil, nil],
    ["professor (nota no semestre corrente)", :professor, "yes", nil],
    ["professor (nota em todo semestre)", :professor, "yes_all_semesters", nil],
    ["professor sem professor vinculado", :professor_sem_vinculo, nil, nil],
    ["professor e coordenador, atuando como coordenação", :professor_coordenador, nil, :coordenacao],
    ["professor e coordenador, atuando como professor", :professor_coordenador, nil, :professor],
    ["aluno", :aluno, nil, nil],
    ["aluno sem aluno vinculado", :aluno_sem_vinculo, nil, nil],
  ].freeze

  def perfil(rotulo)
    PERFIS.find { |p| p.first == rotulo } || raise("perfil #{rotulo} não existe")
  end

  # Põe o banco no estado do perfil e devolve o usuário recarregado, ou nil
  # para o visitante.
  def vestir_perfil(perfil)
    _rotulo, user_key, notas, papel = perfil
    post_grades(notas)
    return if user_key.nil?

    user = @users[user_key]
    user.update_column(:actual_role, Role.const_get("ROLE_#{papel.upcase}")) if papel
    User.find(user.id)
  end

  def label(record, name)
    @labels[record] = name
    record
  end

  def user_with(roles, name, actual_role: nil, **links)
    user = create_confirmed_user(roles, "#{name}@matriz.test", name, "A1b2c3d4!", **links)
    user.update_column(:actual_role, actual_role) if actual_role
    user.reload
  end

  # Papel professor sem professor, ou aluno sem aluno: a validação do User
  # recusa, mas o Ability trata o caso, e dado antigo ou script chega lá.
  def user_without_link(role, name)
    user = User.new(email: "#{name}@matriz.test", name: name, password: "A1b2c3d4!")
    user.skip_confirmation!
    user.save!(validate: false)
    UserRole.create!(user: user, role: role)
    user.update_column(:actual_role, role.id)
    user.reload
  end

  # A orientação exige a autorização do professor no nível da matrícula; os
  # reloads seguem o motivo descrito em spec/models/ability_spec.rb.
  def advise(enrollment, professor)
    FactoryBot.create(:advisement_authorization, professor: professor, level: enrollment.level)
    professor.advisement_authorizations.reload
    FactoryBot.create(:advisement, professor: professor, enrollment: enrollment)
    enrollment.reload
  end

  def post_grades(value)
    CustomVariable.where(variable: "professor_login_can_post_grades").delete_all
    return if value.nil?

    CustomVariable.create!(variable: "professor_login_can_post_grades", value: value)
  end

  # Fora do mapa de cobertura do mutant: a montagem não é o que os exemplos
  # testam (spec/support/coverage_map_pause.rb).
  def build_ability_dataset
    CoverageMapPause.pause { criar_registros }
  end

  def criar_registros
    @labels = {}
    roles = {
      administrador: FactoryBot.create(:role_administrador),
      coordenacao: FactoryBot.create(:role_coordenacao),
      secretaria: FactoryBot.create(:role_secretaria),
      professor: FactoryBot.create(:role_professor),
      aluno: FactoryBot.create(:role_aluno),
      desconhecido: FactoryBot.create(:role_desconhecido),
    }

    # Professores e alunos vêm antes dos usuários: a validação do User exige
    # o vínculo para os papéis professor e aluno.
    @prof_a = label(FactoryBot.create(:professor), "prof_a")
    @prof_b = label(FactoryBot.create(:professor), "prof_b")
    @prof_c = label(FactoryBot.create(:professor), "prof_c")
    @st_a = label(FactoryBot.create(:student), "st_a")
    @st_b = label(FactoryBot.create(:student), "st_b")

    # Usuários. Todos persistidos: as regras de admissão comparam user.id, e um
    # usuário sem id casaria com as pendências sem usuário.
    @users = {
      administrador: user_with([roles[:administrador]], "administrador"),
      coordenacao: user_with([roles[:coordenacao]], "coordenacao"),
      secretaria: user_with([roles[:secretaria]], "secretaria"),
      desconhecido: user_with([roles[:desconhecido]], "desconhecido"),
      professor: user_with([roles[:professor]], "professor", professor: @prof_a),
      professor_sem_vinculo: user_without_link(roles[:professor], "professor_sem_vinculo"),
      professor_coordenador: user_with(
        [roles[:professor], roles[:coordenacao]], "professor_coordenador",
        actual_role: Role::ROLE_COORDENACAO, professor: @prof_c
      ),
      aluno: user_with([roles[:aluno]], "aluno", student: @st_a),
      aluno_sem_vinculo: user_without_link(roles[:aluno], "aluno_sem_vinculo"),
    }
    [@prof_a, @prof_c, @st_a].each(&:reload)

    # Alunos e matrículas: aprovada, aberta e reprovada; status que permite e
    # que proíbe o professor de gerar o boletim, e o aluno de abrir a própria
    # matrícula (o StudentEnrollmentController confere o status e o dono).
    es_permite = label(
      FactoryBot.create(:enrollment_status, professor_can_generate_report: true, user: true), "es_permite"
    )
    es_proibe = label(
      FactoryBot.create(:enrollment_status, professor_can_generate_report: false, user: false), "es_proibe"
    )
    dr_aprovado = label(
      FactoryBot.create(:dismissal_reason, thesis_judgement: DismissalReason::APPROVED), "dr_aprovado"
    )
    dr_reprovado = label(
      FactoryBot.create(:dismissal_reason, thesis_judgement: DismissalReason::REPROVED), "dr_reprovado"
    )
    level = label(FactoryBot.create(:level), "level")

    @enr_a_aprovada = label(
      FactoryBot.create(:enrollment, student: @st_a, level: level, enrollment_status: es_permite),
      "enr_a_aprovada"
    )
    @enr_a_aberta = label(
      FactoryBot.create(:enrollment, student: @st_a, level: level, enrollment_status: es_proibe),
      "enr_a_aberta"
    )
    @enr_b_reprovada = label(
      FactoryBot.create(:enrollment, student: @st_b, level: level, enrollment_status: es_permite),
      "enr_b_reprovada"
    )
    @enr_b_aprovada = label(
      FactoryBot.create(:enrollment, student: @st_b, level: level, enrollment_status: es_proibe),
      "enr_b_aprovada"
    )
    label(FactoryBot.create(:dismissal, enrollment: @enr_a_aprovada, dismissal_reason: dr_aprovado), "dis_a_aprovada")
    label(FactoryBot.create(:dismissal, enrollment: @enr_b_reprovada, dismissal_reason: dr_reprovado), "dis_b_reprovada")
    label(FactoryBot.create(:dismissal, enrollment: @enr_b_aprovada, dismissal_reason: dr_aprovado), "dis_b_aprovada")
    [@enr_a_aprovada, @enr_a_aberta, @enr_b_reprovada, @enr_b_aprovada].each(&:reload)

    advise(@enr_a_aprovada, @prof_a)
    advise(@enr_b_reprovada, @prof_b)
    @prof_a.advisements.each { |advisement| label(advisement, "adv_a") }
    @prof_b.advisements.each { |advisement| label(advisement, "adv_b") }

    # Turmas: do professor no semestre corrente, dele em semestre passado, e de
    # outro professor no semestre corrente.
    current = YearSemester.current
    cc_a_atual = label(
      FactoryBot.create(:course_class, professor: @prof_a, year: current.year, semester: current.semester),
      "cc_a_atual"
    )
    cc_a_antiga = label(
      FactoryBot.create(:course_class, professor: @prof_a, year: current.year - 1, semester: 2),
      "cc_a_antiga"
    )
    cc_b_atual = label(
      FactoryBot.create(:course_class, professor: @prof_b, year: current.year, semester: current.semester),
      "cc_b_atual"
    )
    label(FactoryBot.create(:class_enrollment, course_class: cc_a_atual, enrollment: @enr_a_aprovada), "ce_a_atual")
    ce_a_antiga = label(FactoryBot.create(:class_enrollment, course_class: cc_a_antiga, enrollment: @enr_a_aprovada), "ce_a_antiga")
    label(FactoryBot.create(:class_enrollment, course_class: cc_b_atual, enrollment: @enr_b_reprovada), "ce_b_atual")

    # Pedidos de inscrição: do orientando e de um não orientando; itens
    # solicitado, efetivado e com status nulo. O nulo não passa pela validação,
    # mas a coluna o aceita, e é exatamente a coluna do `cannot` com condição.
    er_a = label(
      FactoryBot.create(:enrollment_request, enrollment: @enr_a_aprovada, year: current.year, semester: current.semester),
      "er_a"
    )
    er_b = label(
      FactoryBot.create(:enrollment_request, enrollment: @enr_b_reprovada, year: current.year, semester: current.semester),
      "er_b"
    )
    label(
      FactoryBot.create(:class_enrollment_request, enrollment_request: er_a, course_class: cc_a_atual),
      "cer_a_solicitada"
    )
    label(
      FactoryBot.create(
        :class_enrollment_request, enrollment_request: er_a, course_class: cc_a_antiga,
        status: ClassEnrollmentRequest::EFFECTED, class_enrollment: ce_a_antiga
      ),
      "cer_a_efetivada"
    )
    cer_a_nula = label(
      FactoryBot.create(:class_enrollment_request, enrollment_request: er_a, course_class: cc_b_atual),
      "cer_a_status_nulo"
    )
    cer_a_nula.update_column(:status, nil)
    label(
      FactoryBot.create(:class_enrollment_request, enrollment_request: er_b, course_class: cc_b_atual),
      "cer_b_solicitada"
    )

    # Projetos e artigos: do professor e alheios; linhas de autoria de cada um
    # e de um artigo ainda não salvo, como o subformulário as monta.
    label(FactoryBot.create(:grant, professor: @prof_a), "grant_a")
    label(FactoryBot.create(:grant, professor: @prof_b), "grant_b")
    label(FactoryBot.create(:grant, professor: @prof_c), "grant_c")
    paper_a = label(FactoryBot.create(:paper, owner: @prof_a), "paper_a")
    # Ordem diferente da do paper_a: a ordem é única por período e dono, e com
    # a mesma ordem a troca de dono seria recusada pela unicidade, não pela
    # guarda que os specs de escrita querem medir.
    paper_b = label(FactoryBot.create(:paper, owner: @prof_b, order: 2), "paper_b")
    label(FactoryBot.create(:paper_professor, paper: paper_a, professor: @prof_b), "pp_a")
    label(FactoryBot.create(:paper_professor, paper: paper_b, professor: @prof_a), "pp_b")
    label(FactoryBot.create(:paper_student, paper: paper_a, student: @st_a), "ps_a")
    label(FactoryBot.create(:paper_student, paper: paper_b, student: @st_b), "ps_b")
    label(PaperProfessor.new(paper: Paper.new, professor: @prof_a), "pp_novo_sem_dono")
    label(PaperStudent.new(paper: Paper.new, student: @st_a), "ps_novo_sem_dono")

    # Declarações: em memória, como no ability_spec — persistir exige uma
    # consulta válida, que não é o que se mede aqui. O argumento extra é o
    # número de matrícula, como o controller passa.
    as_aberta = label(Assertion.new(name: "as_aberta", student_can_generate: true), "as_aberta")
    as_fechada = label(Assertion.new(name: "as_fechada", student_can_generate: false), "as_fechada")
    numbers = [@enr_a_aprovada.enrollment_number, @enr_b_aprovada.enrollment_number]
    @labels[numbers[0]] = "num_enr_a"
    @labels[numbers[1]] = "num_enr_b"
    @extra_args = [as_aberta, as_fechada].index_with([[], [numbers[0]], [numbers[1]]])

    # Processo seletivo: candidatura com pendência do professor, com pendência
    # de outro usuário, com pendência compartilhada (sem usuário) e sem
    # pendência; carta, avaliação, resultado de fase e de ranking sobre elas,
    # cada um com o formulário preenchido que as regras de FilledForm alcançam.
    process = label(FactoryBot.create(:admission_process, :with_letter_template), "processo")
    phase = label(FactoryBot.create(:admission_phase, :with_member_form), "fase")
    ranking = label(FactoryBot.create(:ranking_config), "ranking")
    apps = %w[app_pendente app_outro app_compartilhada app_sem].to_h do |name|
      app = FactoryBot.create(:admission_application, admission_process: process, name: name, email: "#{name}@matriz.test")
      label(app.filled_form, "ff_#{name}")
      [name, label(app, name)]
    end
    label(
      FactoryBot.create(:admission_pendency, admission_application: apps["app_pendente"], admission_phase: phase, user: @users[:professor]),
      "pend_professor"
    )
    label(
      FactoryBot.create(:admission_pendency, admission_application: apps["app_outro"], admission_phase: phase, user: @users[:professor_coordenador]),
      "pend_outro"
    )
    label(
      FactoryBot.create(:admission_pendency, admission_application: apps["app_compartilhada"], admission_phase: phase, user: nil),
      "pend_compartilhada"
    )
    %w[app_pendente app_sem].each do |name|
      letter = label(FactoryBot.create(:letter_request, admission_application: apps[name]), "carta_#{name}")
      label(letter.filled_form, "ff_carta_#{name}")
      result = label(
        FactoryBot.create(:admission_phase_result, admission_application: apps[name], admission_phase: phase),
        "resultado_#{name}"
      )
      label(result.filled_form, "ff_resultado_#{name}")
      rank = label(
        FactoryBot.create(:admission_ranking_result, admission_application: apps[name], ranking_config: ranking),
        "ranking_#{name}"
      )
      label(rank.filled_form, "ff_ranking_#{name}")
    end
    { "professor" => @users[:professor], "outro" => @users[:professor_coordenador] }.each do |who, user|
      evaluation = label(
        FactoryBot.create(:admission_phase_evaluation, admission_application: apps["app_sem"], admission_phase: phase, user: user),
        "avaliacao_#{who}"
      )
      label(evaluation.filled_form, "ff_avaliacao_#{who}")
    end
    label(
      FactoryBot.create(:filled_form_field, filled_form: apps["app_pendente"].filled_form),
      "campo_app_pendente"
    )

    # Bolsas. A alocação é na matrícula aberta, que não tem desligamento, e a
    # suspensão é da alocação. As duas começam amanhã: com bolsa ativa hoje, a
    # matrícula aberta deixaria de receber o desligamento que a matriz de campos
    # troca para ela. Os nomes são fixos: a sequência da factory mudaria o
    # baseline conforme a ordem dos exemplos.
    sponsor = label(FactoryBot.create(:sponsor, name: "sponsor"), "sponsor")
    scholarship_type = label(FactoryBot.create(:scholarship_type, name: "scholarship_type"), "scholarship_type")
    scholarship = label(
      FactoryBot.create(
        :scholarship, sponsor: sponsor, level: level, scholarship_type: scholarship_type,
        scholarship_number: "scholarship"
      ),
      "scholarship"
    )
    sd_a = label(
      FactoryBot.create(
        :scholarship_duration, enrollment: @enr_a_aberta, scholarship: scholarship,
        start_date: 1.day.from_now
      ),
      "sd_a"
    )
    label(
      FactoryBot.create(:scholarship_suspension, scholarship_duration: sd_a, start_date: 1.day.from_now),
      "suspensao"
    )

    # Etapas. O prazo vem antes de prorrogação e cumprimento: sem ele, a factory
    # deles cria nível e prazo de carona e troca o nível da matrícula. O prazo é
    # de semestres para que a etapa não nasça vencida.
    fase_etapa = label(FactoryBot.create(:phase, name: "fase_etapa"), "fase_etapa")
    label(
      FactoryBot.create(:phase_duration, phase: fase_etapa, level: level, deadline_semesters: 4, deadline_days: 0),
      "prazo"
    )
    fase_etapa.reload
    tipo_prorrogacao = label(
      FactoryBot.create(:deferral_type, phase: fase_etapa, name: "tipo_prorrogacao"), "tipo_prorrogacao"
    )
    label(
      FactoryBot.create(
        :deferral, enrollment: @enr_a_aberta, deferral_type: tipo_prorrogacao, approval_date: Date.current
      ),
      "prorrogacao"
    )
    label(FactoryBot.create(:accomplishment, enrollment: @enr_a_aberta, phase: fase_etapa), "cumprimento")

    # Disciplinas. A área e a linha entram na disciplina da turma do professor,
    # a linha na área dela. O calendário é de um semestre antigo, sem turma no
    # conjunto, para não abrir inscrição nem datar lançamento de nota.
    area = label(FactoryBot.create(:research_area, name: "area", code: "area"), "area")
    linha = label(FactoryBot.create(:research_line, name: "linha", research_area: area), "linha")
    datas = %i[
      enrollment_start enrollment_end period_start enrollment_insert enrollment_remove period_end grades_deadline
    ].index_with(Time.zone.local(current.year - 5, 8, 1, 12))
    label(FactoryBot.create(:class_schedule, year: current.year - 5, semester: 2, **datas), "calendario")
    label(FactoryBot.create(:allocation, course_class: cc_a_atual), "alocacao")
    label(
      FactoryBot.create(
        :enrollment_request_comment, enrollment_request: er_a, user: @users[:coordenacao], message: "comentario"
      ),
      "comentario"
    )
    label(FactoryBot.create(:course_research_area, course: cc_a_atual.course, research_area: area), "disciplina_area")
    cc_a_atual.course.reload
    label(FactoryBot.create(:course_research_line, course: cc_a_atual.course, research_line: linha), "disciplina_linha")

    # Professores, alunos e formação. O trancamento é de um semestre futuro, na
    # matrícula aberta: trancamento em curso faria a inscrição e o pedido
    # recusarem a troca para essa matrícula na matriz de campos.
    instituicao = label(FactoryBot.create(:institution, name: "instituicao"), "instituicao")
    curso_formacao = label(
      FactoryBot.create(:major, name: "curso_formacao", institution: instituicao, level: level), "curso_formacao"
    )
    label(FactoryBot.create(:student_major, student: @st_a, major: curso_formacao), "formacao_st_a")
    label(
      FactoryBot.create(
        :affiliation, professor: @prof_a, institution: instituicao, start_date: 2.years.ago, end_date: nil
      ),
      "afiliacao_a"
    )
    label(FactoryBot.create(:professor_research_area, professor: @prof_a, research_area: area), "prof_area_a")
    @prof_a.reload
    label(FactoryBot.create(:professor_research_line, professor: @prof_a, research_line: linha), "prof_linha_a")
    label(
      FactoryBot.create(:thesis_defense_committee_participation, professor: @prof_b, enrollment: @enr_a_aprovada),
      "banca_b"
    )
    label(
      FactoryBot.create(:enrollment_hold, enrollment: @enr_a_aberta, year: current.year + 1, semester: 1),
      "trancamento"
    )

    # Informativos. A consulta é executada ao validar, e em MariaDB por um
    # cliente próprio, que não enxerga o que este conjunto ainda não commitou:
    # o SQL devolve uma linha fixa, igual nos dois bancos, para a declaração
    # ter o que imprimir. A notificação é manual, que a rotina de envio ignora.
    # O documento tem arquivo, para as rotas de download terem o que entregar.
    consulta = label(
      Query.create!(name: "consulta", sql: "SELECT 1 AS id, 'nome' AS name"), "consulta"
    )
    label(
      QueryParam.create!(query: consulta, name: "parametro", value_type: "String", default_value: "parametro"),
      "parametro"
    )
    label(
      Assertion.create!(
        name: "declaracao", query: consulta, assertion_template: "declaracao", student_can_generate: false
      ),
      "declaracao"
    )
    notificacao = label(
      Notification.create!(
        title: "notificacao", query: consulta, frequency: Notification::MANUAL,
        to_template: "destinatario@matriz.test", subject_template: "assunto", body_template: "corpo"
      ),
      "notificacao"
    )
    label(
      NotificationLog.create!(
        notification: notificacao, to: "destinatario@matriz.test", subject: "assunto", body: "corpo"
      ),
      "log"
    )
    arquivo = CarrierWave::Storage::ActiveRecord::ActiveRecordFile.create!(
      original_filename: "documento.pdf", content_type: "application/pdf",
      binary: "documento", medium_hash: Digest::MD5.hexdigest("documento")
    )
    label(
      FactoryBot.create(
        :report, user: @users[:administrador], file_name: "documento.pdf", carrierwave_file: arquivo
      ),
      "documento"
    )
    # A configuração de documentos não vale para tipo nenhum de documento, para
    # os PDFs que as rotas geram continuarem com o cabeçalho padrão. O logo vai
    # direto para a coluna, sem passar pelo disco, para a rota dele ter o que
    # entregar.
    logo = CarrierWave::Storage::ActiveRecord::ActiveRecordFile.create!(
      original_filename: "logo.png", content_type: "image/png",
      binary: "logo", medium_hash: Digest::MD5.hexdigest("logo")
    )
    config_documento = label(
      ReportConfiguration.create!(
        name: "config_documento", text: "config_documento", order: 1, x: 10, y: 20, scale: 1
      ),
      "config_documento"
    )
    config_documento.update_column(:image, logo.medium_hash)

    # Localidades e configurações. O modelo de e-mail tem nome que nenhum envio
    # carrega, para não virar o texto das mensagens que os specs disparam.
    pais = label(FactoryBot.create(:country, name: "pais"), "pais")
    estado = label(FactoryBot.create(:state, name: "estado", code: "UF", country: pais), "estado")
    label(FactoryBot.create(:city, name: "cidade", state: estado), "cidade")
    label(FactoryBot.create(:program_level, level: "3", start_date: 5.years.ago), "nivel_programa")
    label(
      EmailTemplate.create!(
        name: "modelo_email", template_type: EmailTemplate::LIQUID,
        to: "destinatario@matriz.test", subject: "assunto", body: "corpo"
      ),
      "modelo_email"
    )

    # Seleção: comissões e ranking, sobre a fase, o processo e o ranking acima.
    # Nenhuma candidatura do conjunto está numa fase, e a comissão nova não
    # recalcula as pendências delas.
    comissao = label(FactoryBot.create(:admission_committee, name: "comissao"), "comissao")
    # A segunda, sem rótulo, é a comissão para a qual o membro e a fase podem
    # ser trocados.
    FactoryBot.create(:admission_committee, name: "outra_comissao")
    label(
      FactoryBot.create(:admission_committee_member, admission_committee: comissao, user: @users[:coordenacao]),
      "membro"
    )
    label(
      FactoryBot.create(:admission_phase_committee, admission_phase: phase, admission_committee: comissao),
      "fase_comissao"
    )
    label(
      FactoryBot.create(:admission_process_phase, admission_process: process, admission_phase: phase),
      "processo_fase"
    )
    # O ranking do processo usa configuração própria: a usada por um processo não
    # se exclui, e a matriz HTTP deixaria de medir a exclusão da primeira.
    ranking_do_processo = label(
      FactoryBot.create(
        :ranking_config, name: "ranking_do_processo", default_machine: Admissions::RankingMachine.first
      ),
      "ranking_do_processo"
    )
    label(
      FactoryBot.create(:admission_process_ranking, ranking_config: ranking_do_processo, admission_process: process),
      "processo_ranking"
    )
    label(FactoryBot.create(:ranking_group, ranking_config: ranking, name: "grupo_ranking"), "grupo_ranking")

    # Seleção: relatórios e escolaridade. A coluna usa o nome de um campo que já
    # existe. A escolaridade é de um campo próprio, na candidatura sem pendência.
    rel_config = label(FactoryBot.create(:admission_report_config, name: "rel_config"), "rel_config")
    rel_grupo = label(FactoryBot.create(:admission_report_group, admission_report_config: rel_config), "rel_grupo")
    label(FactoryBot.create(:admission_report_column, admission_report_group: rel_grupo, name: "Coluna"), "rel_coluna")
    ficha_sem = apps["app_sem"].filled_form
    campo_escolaridade = FactoryBot.create(
      :filled_form_field, filled_form: ficha_sem, value: nil,
      form_field: FactoryBot.create(
        :form_field, form_template: ficha_sem.form_template, name: "escolaridade",
        field_type: Admissions::FormField::SCHOLARITY,
        configuration: { values: ["Graduação"], statuses: ["Completo"] }.to_json
      )
    )
    label(
      FactoryBot.create(:filled_form_field_scholarity, filled_form_field: campo_escolaridade),
      "escolaridade"
    )

    # Seleção: condição de formulário. Dá ao comitê, ao ranking, ao relatório e à
    # fase uma condição para onde trocar. Por isso é solta: o cadastro que já a
    # tivesse não teria outra.
    label(FactoryBot.create(:form_condition), "condicao")
  end
end
