# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Seção "Disciplinas cursadas no programa" do relatório do edital (issue #516).
# As decisões estão nos comentários do mantenedor na issue: grupo fixo, sempre
# a última seção, fora da configuração salva e do PDF simplificado; uma coluna
# com "Disciplina (ano/semestre): nota" separada por "; ", da mais recente para
# a mais antiga; todas as inscrições em disciplina de todos os alunos que
# casarem com o candidato, pelo mesmo critério da tela de edição da
# candidatura; calculada na geração do relatório.
#
# Os exemplos montam registros de verdade e leem a linha que o relatório
# entrega, sem stub de nota nem de candidatura.
RSpec.describe Admissions::AdmissionReportConfig, "disciplinas cursadas no relatório do edital", type: :model do
  before(:each) do
    @template = create_admission_template("Inscrição com CPF", {
      "cpf" => { field_type: Admissions::FormField::STUDENT_FIELD, configuration: { "field" => "cpf" } },
      "nota" => Admissions::FormField::NUMBER,
    })
    @process = create_closed_admission_process(@template, simple_url: "disciplinas-cursadas")
  end

  def titulo_disciplinas
    "Disciplinas cursadas no programa"
  end

  # Recarregado a cada montagem: o edital guarda as candidaturas da primeira
  # leitura, e a montagem seguinte não veria as criadas depois.
  def processo
    Admissions::AdmissionProcess.find(@process.id)
  end

  def report_with(modes, **attrs)
    report = Admissions::AdmissionReportConfig.new(
      { group_column_tabular: Admissions::AdmissionReportConfig::MERGE, hide_empty_sections: false }.merge(attrs)
    )
    modes.each_with_index do |mode, index|
      report.groups.build(
        order: index + 1, mode: mode, operation: Admissions::AdmissionReportGroup::EXCLUDE, in_simple: true,
        pdf_format: Admissions::AdmissionReportGroup::TABLE
      )
    end
    report
  end

  def ex_aluno(cpf: "529.982.247-25", email: nil)
    FactoryBot.create(:student, cpf: cpf, email: email)
  end

  def matricula(student)
    @matriculas ||= {}
    @matriculas[student.id] ||= FactoryBot.create(:enrollment, student: student)
  end

  def turma(disciplina, ano, semestre, nome_turma: nil, com_nota: true, mostra_turma: true)
    @tipos ||= {}
    tipo = @tipos[[com_nota, mostra_turma]] ||= FactoryBot.create(
      :course_type, has_score: com_nota, show_class_name: mostra_turma
    )
    @disciplinas ||= {}
    curso = @disciplinas[[disciplina, tipo.id]] ||= FactoryBot.create(:course, name: disciplina, course_type: tipo)
    FactoryBot.create(:course_class, course: curso, year: ano, semester: semestre, name: nome_turma)
  end

  def cursou(student, course_class, situacao: ClassEnrollment::APPROVED, nota: nil, **attrs)
    FactoryBot.create(
      :class_enrollment,
      { enrollment: matricula(student), course_class: course_class, situation: situacao, grade: nota }.merge(attrs)
    )
  end

  def candidato(cpf: "", email: nil, nome: "Ana")
    create_application(@process, name: nome, email: email, fields: { "cpf" => cpf, "nota" => "8" })
  end

  def in_table(config, application)
    config[:applications].find { |candidate| candidate.id == application.id }
  end

  # O grupo da seção é o único que não vem da configuração salva. Procurá-lo
  # por ele, e não pelo título, deixa cada exemplo falhar pelo próprio motivo.
  def grupo_fixo(report, config)
    fixos = config[:groups].reject { |group| report.groups.include?(group.group) }
    expect(fixos.size).to eq(1)
    fixos.first
  end

  def secao_disciplinas(report, config)
    grupo_fixo(report, config).sections.first
  end

  def disciplinas_na_linha(report, config, application, simple: false)
    section = secao_disciplinas(report, config)
    report.prepare_row(config, in_table(config, application), simple: simple).select do |element|
      section && element[:column][:section].equal?(section)
    end
  end

  # O valor da célula da seção na linha completa (tela e PDF completo).
  def celula(application, report: report_with([Admissions::AdmissionReportGroup::MAIN]))
    config = report.prepare_table(processo)
    cells = disciplinas_na_linha(report, config, application)
    expect(cells.size).to eq(1)
    cells.first[:value]
  end

  describe "a seção" do
    it "se chama 'Disciplinas cursadas no programa', porque lista também as de aluno regular" do
      report = report_with([Admissions::AdmissionReportGroup::MAIN])
      config = report.prepare_table(processo)
      expect(secao_disciplinas(report, config)[:title]).to eq(titulo_disciplinas)
    end

    it "é a última, qualquer que seja a ordem dos grupos configurados" do
      aluno = ex_aluno
      cursou(aluno, turma("Engenharia de Software", 2026, 1), nota: 80)
      candidato(cpf: "529.982.247-25")
      [
        [Admissions::AdmissionReportGroup::MAIN, Admissions::AdmissionReportGroup::FIELD],
        [Admissions::AdmissionReportGroup::FIELD, Admissions::AdmissionReportGroup::MAIN],
      ].each do |modes|
        report = report_with(modes)
        config = report.prepare_table(processo)
        expect(config[:groups].last).to equal(grupo_fixo(report, config))
        expect(config[:groups].last.sections.size).to eq(1)
        expect(report.groups.size).to eq(2)
      end
    end

    it "fica de fora do PDF simplificado e entra na linha completa" do
      aluno = ex_aluno
      cursou(aluno, turma("Engenharia de Software", 2026, 1), nota: 80)
      ana = candidato(cpf: "529.982.247-25")
      report = report_with([Admissions::AdmissionReportGroup::MAIN])
      config = report.prepare_table(processo)

      expect(disciplinas_na_linha(report, config, ana, simple: true)).to be_empty
      expect(disciplinas_na_linha(report, config, ana).map { |cell| cell[:value] })
        .to eq(["Engenharia de Software (2026/1): 8,0"])
    end

    it "entra também no relatório sem identificar o candidato" do
      aluno = ex_aluno
      cursou(aluno, turma("Engenharia de Software", 2026, 1), nota: 80)
      ana = candidato(cpf: "529.982.247-25")
      report = report_with([Admissions::AdmissionReportGroup::MAIN_ANONYMOUS])
      expect(celula(ana, report: report)).to eq("Engenharia de Software (2026/1): 8,0")
    end
  end

  describe "esconder seções vazias" do
    it "esconde a seção quando nenhum candidato casa com aluno" do
      candidato(cpf: "111.444.777-35")
      report = report_with([Admissions::AdmissionReportGroup::MAIN], hide_empty_sections: true)
      config = report.prepare_table(processo)
      expect(secao_disciplinas(report, config)).to be_nil
    end

    it "esconde a seção quando quem casa não tem disciplina nenhuma" do
      matricula(ex_aluno)
      candidato(cpf: "529.982.247-25")
      report = report_with([Admissions::AdmissionReportGroup::MAIN], hide_empty_sections: true)
      config = report.prepare_table(processo)
      expect(secao_disciplinas(report, config)).to be_nil
    end

    it "mantém a seção, com a célula vazia de quem não casa, quando alguém tem disciplina" do
      cursou(ex_aluno, turma("Engenharia de Software", 2026, 1), nota: 80)
      candidato(cpf: "529.982.247-25", nome: "Ana")
      bia = candidato(cpf: "111.444.777-35", nome: "Bia")
      report = report_with([Admissions::AdmissionReportGroup::MAIN], hide_empty_sections: true)
      expect(celula(bia, report: report)).to eq("")
    end
  end

  describe "o valor da célula" do
    it "escreve a nota com uma casa decimal e vírgula" do
      cursou(ex_aluno, turma("Engenharia de Software", 2026, 1), nota: 70)
      expect(celula(candidato(cpf: "529.982.247-25"))).to eq("Engenharia de Software (2026/1): 7,0")
    end

    it "escreve '-' na disciplina com nota ainda não lançada" do
      cursou(ex_aluno, turma("Engenharia de Software", 2027, 1), situacao: ClassEnrollment::REGISTERED)
      expect(celula(candidato(cpf: "529.982.247-25"))).to eq("Engenharia de Software (2027/1): -")
    end

    it "escreve a nota que não conta no CR como qualquer outra" do
      cursou(ex_aluno, turma("Engenharia de Software", 2026, 1), nota: 80, grade_not_count_in_gpr: true)
      expect(celula(candidato(cpf: "529.982.247-25"))).to eq("Engenharia de Software (2026/1): 8,0")
    end

    it "escreve a situação na disciplina de tipo sem nota" do
      aluno = ex_aluno
      cursou(aluno, turma("Seminários", 2026, 2, com_nota: false), situacao: ClassEnrollment::APPROVED)
      cursou(aluno, turma("Seminários", 2026, 1, com_nota: false), situacao: ClassEnrollment::DISAPPROVED)
      cursou(aluno, turma("Seminários", 2025, 2, com_nota: false), situacao: ClassEnrollment::REGISTERED)
      expect(celula(candidato(cpf: "529.982.247-25"))).to eq(
        "Seminários (2026/2): Aprovado; Seminários (2026/1): Reprovado; Seminários (2025/2): Incompleto"
      )
    end

    it "nomeia a turma, como o histórico, quando o tipo da disciplina mostra o nome da turma" do
      cursou(ex_aluno, turma("Tópicos em ES", 2027, 1, nome_turma: "Mineração"), nota: 90)
      expect(celula(candidato(cpf: "529.982.247-25"))).to eq("Tópicos em ES (Mineração) (2027/1): 9,0")
    end

    it "desempata pelo nome da turma duas turmas da mesma disciplina no mesmo período" do
      aluno = ex_aluno
      cursou(aluno, turma("Tópicos em ES", 2025, 1, nome_turma: "Visualização"), nota: 75)
      cursou(aluno, turma("Tópicos em ES", 2025, 1, nome_turma: "Mineração"), nota: 90)
      expect(celula(candidato(cpf: "529.982.247-25"))).to eq(
        "Tópicos em ES (Mineração) (2025/1): 9,0; Tópicos em ES (Visualização) (2025/1): 7,5"
      )
    end

    it "lista da mais recente para a mais antiga as disciplinas da mesma matrícula" do
      aluno = ex_aluno
      cursou(aluno, turma("Algoritmos", 2025, 2), nota: 60)
      cursou(aluno, turma("Banco de Dados", 2026, 1), nota: 85)
      cursou(aluno, turma("Compiladores", 2025, 2), nota: 95)
      expect(celula(candidato(cpf: "529.982.247-25"))).to eq(
        "Banco de Dados (2026/1): 8,5; Algoritmos (2025/2): 6,0; Compiladores (2025/2): 9,5"
      )
    end

    it "não mistura as disciplinas de um candidato nas de outro" do
      cursou(ex_aluno(cpf: "529.982.247-25"), turma("Algoritmos", 2026, 1), nota: 60)
      cursou(ex_aluno(cpf: "111.444.777-35"), turma("Banco de Dados", 2026, 1), nota: 85)
      ana = candidato(cpf: "529.982.247-25", nome: "Ana")
      bia = candidato(cpf: "111.444.777-35", nome: "Bia")
      report = report_with([Admissions::AdmissionReportGroup::MAIN])
      config = report.prepare_table(processo)
      expect(disciplinas_na_linha(report, config, ana).first[:value]).to eq("Algoritmos (2026/1): 6,0")
      expect(disciplinas_na_linha(report, config, bia).first[:value]).to eq("Banco de Dados (2026/1): 8,5")
    end
  end

  describe "o casamento com o aluno, pelo critério da tela de edição" do
    it "acha o aluno pelo CPF digitado com espaço entre os blocos" do
      cursou(ex_aluno(cpf: "529.982.247-25"), turma("Algoritmos", 2026, 1), nota: 60)
      ana = candidato(cpf: "529 982 247 25")
      expect(ana.students.values.flatten.size).to eq(1)
      expect(celula(ana)).to eq("Algoritmos (2026/1): 6,0")
    end

    it "acha o aluno por qualquer um dos e-mails da ficha" do
      aluno = ex_aluno(cpf: "529.982.247-25", email: "ana.antiga@uff.br, ana@gmail.com")
      cursou(aluno, turma("Algoritmos", 2026, 1), nota: 60)
      ana = candidato(email: "ana@gmail.com")
      expect(ana.students).to eq({ email: [aluno] })
      expect(celula(ana)).to eq("Algoritmos (2026/1): 6,0")
    end

    it "não acha pelo e-mail que só contém o do candidato como pedaço" do
      aluno = ex_aluno(cpf: "529.982.247-25", email: "joana@uff.br")
      cursou(aluno, turma("Algoritmos", 2026, 1), nota: 60)
      ana = candidato(email: "ana@uff.br")
      expect(ana.students).to eq({})
      expect(celula(ana)).to eq("")
    end

    it "junta as disciplinas de todos os alunos que casam" do
      cursou(ex_aluno(cpf: "529.982.247-25"), turma("Algoritmos", 2025, 1), nota: 60)
      cursou(ex_aluno(cpf: "111.444.777-35", email: "ana@gmail.com"), turma("Banco de Dados", 2026, 1), nota: 85)
      ana = candidato(cpf: "529.982.247-25", email: "ana@gmail.com")
      expect(celula(ana)).to eq("Banco de Dados (2026/1): 8,5; Algoritmos (2025/1): 6,0")
    end

    it "mostra a nota lançada depois da inscrição" do
      inscricao = cursou(ex_aluno, turma("Algoritmos", 2026, 2), situacao: ClassEnrollment::REGISTERED)
      ana = candidato(cpf: "529.982.247-25")
      expect(celula(ana)).to eq("Algoritmos (2026/2): -")
      inscricao.update!(situation: ClassEnrollment::APPROVED, grade: 90)
      expect(celula(ana)).to eq("Algoritmos (2026/2): 9,0")
    end
  end

  describe "custo" do
    # A seção busca alunos e disciplinas uma vez por relatório, não uma vez por
    # candidato. Conta só as consultas às tabelas que a seção lê, para não
    # medir o custo dos outros grupos.
    def consultas_da_secao
      count = 0
      callback = lambda do |*, payload|
        next if payload[:name] == "SCHEMA" || payload[:cached]
        count += 1 if payload[:sql].match?(/\b(students|class_enrollments)\b/)
      end
      ActiveSupport::Notifications.subscribed(callback, "sql.active_record") do
        report = report_with([Admissions::AdmissionReportGroup::MAIN])
        config = report.prepare_table(processo)
        config[:applications].each { |application| report.prepare_row(config, application) }
      end
      count
    end

    def candidatos_ex_alunos(quantidade)
      quantidade.times do
        @proximo_cpf = (@proximo_cpf || 0) + 1
        cpf = format("%011d", @proximo_cpf)
        cursou(ex_aluno(cpf: cpf), turma("Algoritmos", 2026, 1), nota: 60)
        candidato(cpf: cpf)
      end
    end

    it "não cresce com o número de candidatos" do
      candidatos_ex_alunos(2)
      com_dois = consultas_da_secao
      candidatos_ex_alunos(4)
      expect(consultas_da_secao).to eq(com_dois)
    end
  end
end
