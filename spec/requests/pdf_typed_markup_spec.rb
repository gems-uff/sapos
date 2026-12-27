# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Os PDFs desenham as tabelas e o cabeçalho com inline_format, que o próprio
# código usa para o negrito. O que veio de um campo é texto e sai como foi
# digitado. O nome do aluno, em especial, nasce na candidatura, digitado por
# alguém sem conta (AdmissionApplication#update_student).
#
# <u> não derruba o PDF: a marca some, e o exemplo acusa cada valor que a
# perdeu. A fonte que não existe é a que derruba.
RSpec.describe "PDFs com marcação digitada nos campos", type: :request do
  before(:each) do
    sign_in create_confirmed_user(
      [FactoryBot.create(:role_administrador)], "adm_marcacao@ic.uff.br", "Adm"
    )
  end

  def printed_text(path)
    get path

    expect(response).to have_http_status(:ok)
    pdf_representation(response.body)
  end

  def expect_as_typed(text, typed)
    expect(typed.reject { |value| text.include?(value) }).to eq([])
  end

  # O valor que o PDF repete: uma cópia certa esconderia a que perdeu a marca.
  def expect_times(text, times)
    expect(times.keys.index_with { |value| text.scan(value).size }).to eq(times)
  end

  def pages(text)
    text.split(/^── página \d+ ──\n/).drop(1)
  end

  describe "nome que veio da candidatura" do
    def enrollment_of(typed)
      template = create_admission_template("Inscricao", { "campo" => Admissions::FormField::STRING })
      process = create_closed_admission_process(template, simple_url: "marcacao-aluno")
      application = create_application(process, name: typed, email: "ana@example.com")
      student = Student.new(cpf: "000.000.000-00")
      application.update_student(student)
      student.save!
      FactoryBot.create(:enrollment, student: student, enrollment_number: "M1")
    end

    def pdf_paths(enrollment)
      course_class = FactoryBot.create(:course_class)
      FactoryBot.create(:class_enrollment, enrollment: enrollment, course_class: course_class)
      FactoryBot.create(:advisement_authorization, professor: course_class.professor, level: enrollment.level)
      FactoryBot.create(:advisement, enrollment: enrollment, professor: course_class.professor)
      {
        "historico" => academic_transcript_pdf_enrollment_path(enrollment, format: :pdf),
        "boletim" => grades_report_pdf_enrollment_path(enrollment, format: :pdf),
        "matriculas" => to_pdf_enrollments_path(format: :pdf),
        "orientacoes" => to_pdf_advisements_path(format: :pdf),
        "turma" => summary_pdf_course_class_path(course_class, format: :pdf),
      }
    end

    ["Ana Comum", "Ana <font name='x'>", "<font name='x'>Ana</font>", "Ana <a href='h:x'>"].each do |typed|
      it "sai como digitado nos PDFs do aluno: #{typed}" do
        pdf_paths(enrollment_of(typed)).each do |name, path|
          expect(printed_text(path)).to include(typed), "#{name} sem #{typed}"
          expect(response.body.b).not_to include("/URI"), "#{name} com link"
        end
      end
    end

    # A lista de notas fica numa página e a de e-mails na outra, cada uma com a
    # sua célula para o nome.
    it "sai como digitado nas duas páginas do resumo da turma" do
      typed = "<font name='x'>Ana</font>"
      text = printed_text(pdf_paths(enrollment_of(typed)).fetch("turma"))

      expect(pages(text).map { |page| page.scan(typed).size }).to eq([1, 1])
    end
  end

  describe "campos da matrícula" do
    before(:each) do
      level = FactoryBot.create(:level, name: "Nivel<u>")
      professor = FactoryBot.create(:professor, name: "Orientador<u>")
      research_area = FactoryBot.create(:research_area, name: "Area<u>")
      FactoryBot.create(:professor_research_area, professor: professor, research_area: research_area)
      @enrollment = FactoryBot.create(
        :enrollment, level: level, enrollment_number: "M<u>1", admission_date: Date.new(2020, 3, 1),
        research_area: research_area,
        student: FactoryBot.create(
          :student, name: "Ana<u>", cpf: "C<u>1", identity_number: "I<u>1",
          identity_issuing_body: "O<u>1", identity_issuing_place: "L<u>1",
          birth_country: FactoryBot.create(:country, name: "Pais", nationality: "N<u>1")
        )
      )
      course = FactoryBot.create(
        :course, name: "Curso<u>&lt;", code: "D<u>1",
        course_type: FactoryBot.create(:course_type, has_score: true)
      )
      course_class = FactoryBot.create(:course_class, course: course, professor: professor, year: 2020, semester: 1)
      FactoryBot.create(
        :class_enrollment, course_class: course_class, enrollment: @enrollment,
        situation: ClassEnrollment::APPROVED, grade: 80,
        grade_not_count_in_gpr: true, justification_grade_not_count_in_gpr: "Justificativa<u>"
      )
      language = FactoryBot.create(:phase, name: "Idioma<u>", is_language: true)
      FactoryBot.create(:phase_duration, phase: language, level: level)
      FactoryBot.create(:accomplishment, enrollment: @enrollment, phase: language, conclusion_date: Date.new(2020, 12, 1))
      FactoryBot.create(
        :deferral, enrollment: @enrollment, approval_date: Date.new(2021, 1, 10),
        deferral_type: FactoryBot.create(:deferral_type, name: "Prorrogacao<u>", phase: language)
      )
      scholarship = FactoryBot.create(
        :scholarship, sponsor: FactoryBot.create(:sponsor, name: "Agencia<u>"), level: level,
        scholarship_number: "B<u>1", start_date: Date.new(2020, 3, 1), end_date: Date.new(2022, 2, 28)
      )
      FactoryBot.create(
        :scholarship_duration, enrollment: @enrollment, scholarship: scholarship,
        start_date: Date.new(2020, 3, 1), end_date: Date.new(2020, 12, 31)
      )
      FactoryBot.create(:advisement_authorization, professor: professor, level: level)
      FactoryBot.create(:advisement, professor: professor, enrollment: @enrollment)
      FactoryBot.create(:program_level, start_date: Date.new(2010, 1, 1), end_date: nil, ordinance: "Portaria<u>")
      member = FactoryBot.create(:professor, name: "Banca<u>")
      FactoryBot.create(
        :affiliation, professor: member, institution: FactoryBot.create(:institution, name: "Instituicao<u>"),
        start_date: Date.new(2010, 1, 1), end_date: nil
      )
      FactoryBot.create(:thesis_defense_committee_participation, professor: member, enrollment: @enrollment)
      @enrollment.update!(
        thesis_title: "Titulo<u>", thesis_defense_date: Date.new(2021, 3, 15),
        obs_to_academic_transcript: "Observacao<u>"
      )
      FactoryBot.create(
        :dismissal, enrollment: @enrollment, date: Date.new(2021, 3, 20),
        dismissal_reason: FactoryBot.create(
          :dismissal_reason, name: "Motivo<u>", thesis_judgement: DismissalReason::APPROVED, show_advisor_name: true
        )
      )
    end

    let(:shared) do
      %w[
        Ana<u> M<u>1 N<u>1 I<u>1 O<u>1 L<u>1 C<u>1 Nivel<u> Portaria<u> Area<u> D<u>1 Curso<u>&lt;
        Justificativa<u> Titulo<u> Orientador<u> Banca<u> Instituicao<u> Observacao<u>
      ]
    end

    it "saem como digitados no histórico" do
      text = printed_text(academic_transcript_pdf_enrollment_path(@enrollment, format: :pdf))

      expect_as_typed(text, shared + %w[Idioma<u>])
      # Na tabela de notas e na justificativa da nota fora do CR.
      expect_times(text, "D<u>1" => 2)
    end

    it "saem como digitados no boletim" do
      text = printed_text(grades_report_pdf_enrollment_path(@enrollment, format: :pdf))

      expect_as_typed(text, shared + %w[Motivo<u> Idioma<u> Prorrogacao<u> B<u>1 Agencia<u>])
      expect_times(text, "D<u>1" => 2)
    end

    it "saem como digitados na lista de bolsas e na de alocações" do
      expect_as_typed(
        printed_text(to_pdf_scholarships_path(format: :pdf)), %w[B<u>1 Nivel<u> Agencia<u>]
      )
      expect_as_typed(
        printed_text(to_pdf_scholarship_durations_path(format: :pdf)), %w[B<u>1 M<u>1]
      )
    end
  end

  # A busca volta impressa no topo da lista: a matrícula como foi digitada na
  # busca, os outros filtros pelo nome do registro escolhido.
  it "imprime como digitados os filtros da lista de matrículas" do
    enrollment = FactoryBot.create(
      :enrollment, enrollment_number: "M<u>1",
      student: FactoryBot.create(:student, name: "Ana<u>"), level: FactoryBot.create(:level, name: "Nivel<u>")
    )

    get enrollments_path(search: {
      enrollment_number: "M<u>1", student: enrollment.student_id.to_s, level: enrollment.level_id.to_s,
      enrollment_status: "", admission_date: { month: "", year: "" }, active: "all",
      scholarship_durations_active: "", professor: "",
      accomplishments: { phase: "", day: "", month: "", year: "" },
      delayed_phase: { phase: "", day: "", month: "", year: "" },
      course_class_year_semester: { year: "", semester: "", course: "" },
      research_area: "", research_line: "", enrollment_hold: { hold: "0", active: "" }
    })
    text = printed_text(to_pdf_enrollments_path(format: :pdf))

    # Uma vez no filtro e outra na linha da lista.
    expect(text.scan("M<u>1").size).to eq(2)
    expect(text.scan("Ana<u>").size).to eq(2)
    expect(text).to include("Nivel<u>")
  end

  describe "turma e quadro de horários" do
    before(:each) do
      @course_class = FactoryBot.create(
        :course_class, year: 2020, semester: 1,
        course: FactoryBot.create(:course, name: "Curso<u>"),
        professor: FactoryBot.create(:professor, name: "Docente<u>")
      )
      FactoryBot.create(
        :allocation, course_class: @course_class, day: "Terça", start_time: 10, end_time: 12, room: "S<u>1"
      )
      enrollment = FactoryBot.create(
        :enrollment, enrollment_number: "M<u>1", student: FactoryBot.create(:student, name: "Ana<u>")
      )
      # O modelo recusa este endereço, mas só confere o novo ou alterado: o que foi
      # gravado sem passar pela conferência continua no banco e sai na lista.
      enrollment.student.update_column(:email, "ana<u>@x.y")
      FactoryBot.create(:class_enrollment, course_class: @course_class, enrollment: enrollment, obs: "Obs<u>")
    end

    it "o resumo da turma sai com os campos como digitados" do
      text = printed_text(summary_pdf_course_class_path(@course_class, format: :pdf))

      expect_as_typed(text, %w[Curso<u> M<u>1 Ana<u> Obs<u> Docente<u>])
      grades, emails = pages(text)
      expect_as_typed(grades, %w[Curso<u> M<u>1 Ana<u> Obs<u> Docente<u>])
      expect_as_typed(emails, %w[Curso<u> M<u>1 Ana<u> ana<u>@x.y])
    end

    it "o quadro sai com os campos como digitados, e a frase falada sem escape" do
      schedule = FactoryBot.create(:class_schedule, year: 2020, semester: 1)
      text = printed_text(class_schedule_pdf_class_schedule_path(schedule, format: :pdf))

      drawn, spoken = text.split("ActualText ──")
      expect_as_typed(drawn, %w[Curso<u> Docente<u> S<u>1])
      expect(spoken).to include("Sala: S<u>1")
    end

    it "o quadro sai com o nome da disciplina sob demanda como digitado" do
      FactoryBot.create(
        :course, name: "Demanda<u>", course_type: FactoryBot.create(:course_type, on_demand: true)
      )
      schedule = FactoryBot.create(:class_schedule, year: 2020, semester: 1)
      text = printed_text(class_schedule_pdf_class_schedule_path(schedule, format: :pdf))

      drawn, spoken = text.split("ActualText ──")
      expect(drawn).to include("Demanda<u>")
      expect(spoken).to include("Demanda<u>. ")
    end
  end
end
