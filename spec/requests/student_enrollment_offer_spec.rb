# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# O pedido de inscrição só aceita o que a tela ofereceu ao aluno: as turmas da
# grade do semestre e, na disciplina sob demanda listada, um dos professores do
# seletor. A disciplina sob demanda cria a turma ao ser pedida, então aceitar
# professor ou disciplina de fora da oferta grava turma que ninguém abriu.
RSpec.describe "StudentEnrollmentController offer check", type: :request do
  before(:each) do
    role = FactoryBot.create(:role_aluno)
    @level = FactoryBot.create(:level, name: "Mestrado")
    status = FactoryBot.create(:enrollment_status, name: "Regular", user: true)
    student = FactoryBot.create(:student, name: "Ana")
    @enrollment = FactoryBot.create(
      :enrollment, enrollment_number: "M01", student: student,
      level: @level, enrollment_status: status
    )
    user = create_confirmed_user(
      [role], "ana.sapos@ic.uff.br", "Ana", "A1b2c3d4!", student: student
    )
    sign_in user
    FactoryBot.create(
      :class_schedule, year: 2026, semester: 2,
      enrollment_start: 3.days.ago, enrollment_end: 3.days.from_now
    )
    @on_demand_type = FactoryBot.create(:course_type, on_demand: true)
    @course = FactoryBot.create(:course, course_type: @on_demand_type)
    @accredited = FactoryBot.create(:professor, name: "Credenciado")
    FactoryBot.create(
      :advisement_authorization, professor: @accredited, level: @level,
      start_date: Date.current - 1.day, end_date: nil
    )
    @outsider = FactoryBot.create(:professor, name: "ForaDaLista")
  end

  def submit(course_class_ids: [], course_ids: {})
    post "/enrollment/#{@enrollment.id}/enroll/2026-2", params: {
      enrollment_request: {
        course_class_ids: [""] + course_class_ids.map(&:to_s), message: "",
        course_ids: course_ids.to_h do |course, professor|
          [course.id.to_s, { selected: "1", professor: professor.id.to_s }]
        end
      }
    }
  end

  def classes_of(course, professor)
    CourseClass.where(
      course: course, professor: professor, year: 2026, semester: 2
    )
  end

  def rejected!
    expect(response).to have_http_status(:ok)
    expect(flash[:alert]).to eq(
      I18n.t("student_enrollment.enroll.errors.not_offered")
    )
    expect(ClassEnrollmentRequest.count).to eq(0)
  end

  describe "on-demand course" do
    it "creates the class for a professor of the selector" do
      submit(course_ids: { @course => @accredited })

      expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
      expect(classes_of(@course, @accredited).count).to eq(1)
      expect(ClassEnrollmentRequest.count).to eq(1)
    end

    it "accepts the professor of a class already open in the semester" do
      FactoryBot.create(
        :course_class, course: @course, professor: @outsider,
        year: 2026, semester: 2
      )

      submit(course_ids: { @course => @outsider })

      expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
      expect(classes_of(@course, @outsider).count).to eq(1)
      expect(ClassEnrollmentRequest.count).to eq(1)
    end

    it "rejects a professor outside the selector without creating a class" do
      submit(course_ids: { @course => @outsider })

      rejected!
      expect(classes_of(@course, @outsider)).to be_empty
    end

    it "rejects an unavailable course that has no class in the semester" do
      @course.update!(available: false)

      submit(course_ids: { @course => @accredited })

      rejected!
      expect(classes_of(@course, @accredited)).to be_empty
    end

    # A gravação recusada pelo modelo (aqui, choque de horário) acontece
    # depois de criada a turma sob demanda, e a página volta com ela marcada
    # entre as turmas. Reenviar a página, sem o choque, tem de valer.
    it "accepts on resubmit the class created by a save the model refused" do
      regular_type = FactoryBot.create(:course_type, on_demand: false)
      first, second = 2.times.map do
        course_class = FactoryBot.create(
          :course_class,
          course: FactoryBot.create(:course, course_type: regular_type),
          professor: @outsider, year: 2026, semester: 2
        )
        FactoryBot.create(:allocation, course_class: course_class)
        course_class
      end

      submit(
        course_class_ids: [first.id, second.id],
        course_ids: { @course => @accredited }
      )
      expect(response).to have_http_status(:ok)
      expect(ClassEnrollmentRequest.count).to eq(0)
      created = classes_of(@course, @accredited).sole

      post "/enrollment/#{@enrollment.id}/enroll/2026-2", params: {
        enrollment_request: {
          course_class_ids: ["", first.id.to_s, created.id.to_s], message: "",
          course_ids: {
            @course.id.to_s => { selected: "0", professor: @accredited.id.to_s }
          }
        }
      }

      expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
      expect(ClassEnrollmentRequest.where(course_class: created).count).to eq(1)
    end

    it "rejects a class of the course from another semester" do
      course_class = FactoryBot.create(
        :course_class, course: @course, professor: @accredited,
        year: 2020, semester: 1
      )

      submit(course_class_ids: [course_class.id])

      rejected!
    end

    # A recusa redesenha a própria página, e a mensagem pede para recarregá-la:
    # a página recarregada não pode repetir o alerta.
    it "shows the refusal alert only on the page that refused" do
      submit(course_ids: { @course => @outsider })
      rejected!
      alerta = I18n.t("student_enrollment.enroll.errors.not_offered")
      expect(response.body).to include(alerta)

      get "/enrollment/#{@enrollment.id}/enroll/2026-2"

      expect(response).to have_http_status(:ok)
      expect(flash[:alert]).to be_nil
      expect(response.body).not_to include(alerta)
    end

    it "rejects a course that is not on demand without creating a class" do
      regular = FactoryBot.create(
        :course, course_type: FactoryBot.create(:course_type, on_demand: false)
      )

      submit(course_ids: { regular => @accredited })

      rejected!
      expect(classes_of(regular, @accredited)).to be_empty
    end

    it "rejects a professor offered only for another course" do
      other = FactoryBot.create(:course, course_type: @on_demand_type)
      FactoryBot.create(
        :course_class, course: other, professor: @outsider,
        year: 2026, semester: 2
      )

      submit(course_ids: { @course => @outsider })

      rejected!
      expect(classes_of(@course, @outsider)).to be_empty
    end

    # A página não desenha a linha da disciplina que o aluno não pode pedir
    # agora. Sem a linha não há oferta: aceitar o envio criaria a turma antes
    # de o modelo recusar o pedido.
    describe "course whose row the page does not draw" do
      def selectors_drawn
        get "/enrollment/#{@enrollment.id}/enroll/2026-2"
        Nokogiri::HTML(response.body).css(
          "#enrollment_request-course_ids-#{@course.id}-professor"
        ).size
      end

      def approve_in_the_past(allow_multiple_classes:)
        @on_demand_type.update!(
          allow_multiple_classes: allow_multiple_classes, has_score: true
        )
        FactoryBot.create(
          :class_enrollment, enrollment: @enrollment,
          course_class: FactoryBot.create(
            :course_class, course: @course, professor: @accredited,
            year: 2020, semester: 1
          ),
          situation: ClassEnrollment::APPROVED, grade: 90
        )
      end

      def adjustment_period(insert_until:)
        ClassSchedule.last.update!(
          enrollment_start: 30.days.ago, enrollment_end: 20.days.ago,
          period_start: 10.days.ago, enrollment_insert: insert_until,
          enrollment_remove: 3.days.from_now
        )
      end

      it "creates the class while insertion is open (control)" do
        adjustment_period(insert_until: 3.days.from_now)
        expect(selectors_drawn).to eq(1)

        submit(course_ids: { @course => @accredited })

        expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
        expect(classes_of(@course, @accredited).count).to eq(1)
      end

      it "rejects without creating a class when only removal is open" do
        adjustment_period(insert_until: 1.day.ago)
        expect(selectors_drawn).to eq(0)

        submit(course_ids: { @course => @accredited })

        expect(classes_of(@course, @accredited)).to be_empty
        rejected!
      end

      it "creates the class of an approved course that can be repeated (control)" do
        approve_in_the_past(allow_multiple_classes: true)
        expect(selectors_drawn).to eq(1)

        submit(course_ids: { @course => @accredited })

        expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
        expect(classes_of(@course, @accredited).count).to eq(1)
      end

      it "rejects without creating a class when the course is already approved" do
        approve_in_the_past(allow_multiple_classes: false)
        expect(selectors_drawn).to eq(0)

        submit(course_ids: { @course => @accredited })

        expect(classes_of(@course, @accredited)).to be_empty
        rejected!
      end
    end
  end

  # O banco lê "12", "012", "12abc" e o inteiro 12 do JSON como a mesma turma;
  # o pedido também tem de ler, ou a turma entra duas vezes nele.
  describe "same class written in different ways" do
    before(:each) do
      @on_demand_class = FactoryBot.create(
        :course_class, course: @course, professor: @accredited,
        year: 2026, semester: 2
      )
      @regular_class = FactoryBot.create(
        :course_class, professor: @accredited, year: 2026, semester: 2,
        course: FactoryBot.create(
          :course, course_type: FactoryBot.create(:course_type, on_demand: false)
        )
      )
    end

    def requested_class_ids
      ClassEnrollmentRequest.order(:id).pluck(:course_class_id)
    end

    it "requests once the class repeated in the same form (control)" do
      submit(course_class_ids: [@on_demand_class.id, @on_demand_class.id])

      expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
      expect(requested_class_ids).to eq([@on_demand_class.id])
    end

    it "requests once the class repeated with extra characters" do
      id = @on_demand_class.id
      submit(course_class_ids: [id, "0#{id}", "#{id}abc"])

      expect(requested_class_ids).to eq([id])
      expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
    end

    it "requests once the class sent as number and as string in JSON" do
      id = @regular_class.id
      post "/enrollment/#{@enrollment.id}/enroll/2026-2",
        params: {
          enrollment_request: { course_class_ids: [id, id.to_s], message: "" }
        }, as: :json

      expect(requested_class_ids).to eq([id])
      expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
    end

    it "rejects an id that is not a number" do
      submit(course_class_ids: ["abc"])

      rejected!
    end
  end

  describe "enrollment of another student" do
    it "is denied without creating a class" do
      other = FactoryBot.create(
        :enrollment, enrollment_number: "M02", level: @level,
        student: FactoryBot.create(:student, name: "Bia"),
        enrollment_status: @enrollment.enrollment_status
      )

      post "/enrollment/#{other.id}/enroll/2026-2", params: {
        enrollment_request: {
          course_class_ids: [""], message: "",
          course_ids: {
            @course.id.to_s => {
              selected: "1", professor: @accredited.id.to_s
            }
          }
        }
      }

      # AccessDenied sai como 500 (ver student_enrollment_spec.rb).
      expect(response).to have_http_status(:internal_server_error)
      expect(classes_of(@course, @accredited)).to be_empty
      expect(EnrollmentRequest.count).to eq(0)
    end
  end

  describe "regular class" do
    before(:each) do
      regular_type = FactoryBot.create(:course_type, on_demand: false)
      @regular = FactoryBot.create(:course, course_type: regular_type)
    end

    it "accepts a class of the semester grid" do
      course_class = FactoryBot.create(
        :course_class, course: @regular, professor: @accredited,
        year: 2026, semester: 2
      )

      submit(course_class_ids: [course_class.id])

      expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
      expect(ClassEnrollmentRequest.where(course_class: course_class).count)
        .to eq(1)
    end

    it "rejects a class of another semester" do
      course_class = FactoryBot.create(
        :course_class, course: @regular, professor: @accredited,
        year: 2020, semester: 1
      )

      submit(course_class_ids: [course_class.id])

      rejected!
    end

    it "keeps a class already in the request even if the grid no longer lists it" do
      course_class = FactoryBot.create(
        :course_class, course: @regular, professor: @accredited,
        year: 2026, semester: 2
      )
      submit(course_class_ids: [course_class.id])
      expect(ClassEnrollmentRequest.count).to eq(1)
      course_class.update!(not_schedulable: true)

      submit(course_class_ids: [course_class.id])

      expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
      expect(flash[:alert]).to be_nil
      expect(ClassEnrollmentRequest.count).to eq(1)
    end

    # A turma marcada "Não aparecer no QH" (turma cancelada, por exemplo) sai
    # da página, e o envio não a traz. O save do aluno, que só acrescenta
    # outra turma, não pode ler isso como desmarcar.
    describe "class the page no longer draws" do
      before(:each) do
        @hidden = FactoryBot.create(
          :course_class, course: @regular, professor: @accredited,
          year: 2026, semester: 2
        )
        @other = FactoryBot.create(
          :course_class,
          course: FactoryBot.create(:course, course_type: @regular.course_type),
          professor: @accredited, year: 2026, semester: 2
        )
      end

      def request_of(course_class, action:, status:)
        enrollment_request = EnrollmentRequest.find_or_create_by!(
          enrollment: @enrollment, year: 2026, semester: 2
        )
        ClassEnrollmentRequest.create!(
          enrollment_request: enrollment_request, course_class: course_class,
          action: action, status: status
        )
      end

      # O que a página real envia: as caixas que ela desenha marcadas.
      def submit_page_adding(course_class)
        get "/enrollment/#{@enrollment.id}/enroll/2026-2"
        checked = Nokogiri::HTML(response.body).css(
          "input[name='enrollment_request[course_class_ids][]'][checked]"
        ).map { |input| input["value"] }
        expect(checked).not_to include(@hidden.id.to_s)
        submit(course_class_ids: checked + [course_class.id])
      end

      it "adds the other class (control)" do
        submit_page_adding(@other)

        expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
        expect(ClassEnrollmentRequest.where(course_class: @other).count).to eq(1)
      end

      it "keeps a requested insertion of the hidden class" do
        cer = request_of(
          @hidden, action: ClassEnrollmentRequest::INSERT,
          status: ClassEnrollmentRequest::REQUESTED
        )
        @hidden.update!(not_schedulable: true)

        submit_page_adding(@other)

        expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
        expect(cer.reload.action).to eq(ClassEnrollmentRequest::INSERT)
        expect(cer.status).to eq(ClassEnrollmentRequest::REQUESTED)
      end

      it "keeps an effected insertion of the hidden class" do
        cer = request_of(
          @hidden, action: ClassEnrollmentRequest::INSERT,
          status: ClassEnrollmentRequest::EFFECTED
        )
        @hidden.update!(not_schedulable: true)

        submit_page_adding(@other)

        expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
        expect(cer.reload.action).to eq(ClassEnrollmentRequest::INSERT)
        expect(cer.status).to eq(ClassEnrollmentRequest::EFFECTED)
      end

      it "saves while removal is closed, with an effected insertion of the hidden class" do
        cer = request_of(
          @hidden, action: ClassEnrollmentRequest::INSERT,
          status: ClassEnrollmentRequest::EFFECTED
        )
        @hidden.update!(not_schedulable: true)
        ClassSchedule.last.update!(
          enrollment_start: 30.days.ago, enrollment_end: 20.days.ago,
          period_start: 10.days.ago, enrollment_insert: 3.days.from_now,
          enrollment_remove: 1.day.ago
        )

        submit_page_adding(@other)

        expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
        expect(cer.reload.action).to eq(ClassEnrollmentRequest::INSERT)
        expect(ClassEnrollmentRequest.where(course_class: @other).count).to eq(1)
      end

      # O pedido da turma oculta volta ao envio, mas o aluno não o vê nem o
      # desmarca: se ele deixou de validar (aqui, a troca cuja remoção a
      # secretaria negou), revalidá-lo barraria toda gravação do aluno. Fica
      # intocado, para a secretaria resolver.
      it "saves with a hidden insertion that no longer validates" do
        single = FactoryBot.create(
          :course_type, on_demand: false, allow_multiple_classes: false
        )
        course = FactoryBot.create(:course, course_type: single)
        current = FactoryBot.create(
          :course_class, course: course, professor: @accredited,
          year: 2026, semester: 2
        )
        wanted = FactoryBot.create(
          :course_class, course: course, professor: @outsider,
          year: 2026, semester: 2
        )
        removal = request_of(
          current, action: ClassEnrollmentRequest::REMOVE,
          status: ClassEnrollmentRequest::REQUESTED
        )
        insertion = request_of(
          wanted, action: ClassEnrollmentRequest::INSERT,
          status: ClassEnrollmentRequest::REQUESTED
        )
        removal.set_status!(ClassEnrollmentRequest::INVALID)
        wanted.update!(not_schedulable: true)

        submit_page_adding(@other)

        expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
        expect(insertion.reload.action).to eq(ClassEnrollmentRequest::INSERT)
        expect(insertion.status).to eq(ClassEnrollmentRequest::REQUESTED)
        expect(ClassEnrollmentRequest.where(course_class: @other).count).to eq(1)
      end

      it "keeps an effected removal of the hidden class" do
        cer = request_of(
          @hidden, action: ClassEnrollmentRequest::REMOVE,
          status: ClassEnrollmentRequest::EFFECTED
        )
        @hidden.update!(not_schedulable: true)

        submit_page_adding(@other)

        expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
        expect(cer.reload.action).to eq(ClassEnrollmentRequest::REMOVE)
        expect(cer.status).to eq(ClassEnrollmentRequest::EFFECTED)
      end
    end
  end
end
