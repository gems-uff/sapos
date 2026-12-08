# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Inscrição do aluno: só a adição aberta", type: :request do
  before(:each) do
    level = FactoryBot.create(:level)
    status = FactoryBot.create(:enrollment_status, user: true)
    student = FactoryBot.create(:student, email: "aluna.adicao@ic.uff.br")
    @enrollment = FactoryBot.create(
      :enrollment, student: student, level: level, enrollment_status: status
    )
    sign_in create_confirmed_user(
      [FactoryBot.create(:role_aluno)], "aluna.adicao@ic.uff.br", "Aluna",
      "A1b2c3d4!", student: student
    )
    allow(Notifier).to receive(:send_emails)

    type = FactoryBot.create(
      :course_type, schedulable: true, on_demand: false,
      allow_multiple_classes: false
    )
    @effected_class = turma(type, "Segunda", 11, 13)
    @conflicting_class = turma(type, "Segunda", 12, 14)
    @other_class = turma(type, "Terça", 11, 13)

    @pedido = FactoryBot.create(
      :enrollment_request, enrollment: @enrollment, year: 2026, semester: 2
    )
    @effected = FactoryBot.create(
      :class_enrollment_request, enrollment_request: @pedido,
      course_class: @effected_class, action: ClassEnrollmentRequest::INSERT,
      status: ClassEnrollmentRequest::EFFECTED
    )
  end

  def turma(type, day, start_time, end_time)
    course_class = FactoryBot.create(
      :course_class, year: 2026, semester: 2,
      course: FactoryBot.create(:course, course_type: type, available: true)
    )
    FactoryBot.create(
      :allocation, course_class: course_class, day: day,
      start_time: start_time, end_time: end_time
    )
    course_class
  end

  def janela(remocao_ate:)
    FactoryBot.create(
      :class_schedule, year: 2026, semester: 2,
      enrollment_start: 30.days.ago, enrollment_end: 20.days.ago,
      period_start: 10.days.ago, enrollment_insert: 3.days.from_now,
      enrollment_remove: remocao_ate
    )
  end

  def gravar(*course_classes)
    post save_student_enroll_path(id: @enrollment.id, year: 2026, semester: 2),
      params: { enrollment_request: {
        course_class_ids: [""] + course_classes.map { |c| c.id.to_s },
        message: ""
      } }
  end

  def checkbox(course_class)
    Nokogiri::HTML(response.body).at_css(
      "input[type=checkbox][value='#{course_class.id}']" \
      "[name='enrollment_request[course_class_ids][]']"
    )
  end

  def locked?(course_class)
    checkbox(course_class)["onclick"].to_s.include?("return false")
  end

  def on_demand_checkbox(course)
    Nokogiri::HTML(response.body).at_css(
      "input[type=checkbox]" \
      "[name='enrollment_request[course_ids][#{course.id}][selected]']"
    )
  end

  def on_demand_locked?(course)
    on_demand_checkbox(course)["onclick"].to_s.include?("return false")
  end

  def pedido_sob_demanda(status)
    type = FactoryBot.create(
      :course_type, on_demand: true, allow_multiple_classes: true
    )
    course = FactoryBot.create(:course, course_type: type, available: true)
    professor = FactoryBot.create(:professor)
    FactoryBot.create(
      :advisement_authorization, professor: professor,
      level: @enrollment.level, start_date: Date.current - 1.day, end_date: nil
    )
    FactoryBot.create(
      :class_enrollment_request, enrollment_request: @pedido,
      course_class: FactoryBot.create(
        :course_class, course: course, professor: professor,
        year: 2026, semester: 2
      ),
      action: ClassEnrollmentRequest::INSERT, status: status
    )
    course
  end

  context "com a remoção já fechada" do
    before(:each) { janela(remocao_ate: 1.day.ago) }

    it "deixa desmarcar a turma recusada por conflito de horário" do
      gravar(@effected_class, @conflicting_class)

      expect(response.body).to include("conflito de horário")
      expect(locked?(@conflicting_class)).to be(false)
    end

    it "deixa desmarcar a adição solicitada já gravada" do
      FactoryBot.create(
        :class_enrollment_request, enrollment_request: @pedido,
        course_class: @other_class, action: ClassEnrollmentRequest::INSERT,
        status: ClassEnrollmentRequest::REQUESTED
      )
      get "/enrollment/#{@enrollment.id}/enroll/2026-2"

      expect(locked?(@other_class)).to be(false)
    end

    it "mantém travada a adição efetivada (controle)" do
      get "/enrollment/#{@enrollment.id}/enroll/2026-2"

      expect(locked?(@effected_class)).to be(true)
    end

    it "mantém travada a adição já validada (controle)" do
      FactoryBot.create(
        :class_enrollment_request, enrollment_request: @pedido,
        course_class: @other_class, action: ClassEnrollmentRequest::INSERT,
        status: ClassEnrollmentRequest::VALID
      )
      get "/enrollment/#{@enrollment.id}/enroll/2026-2"

      expect(locked?(@other_class)).to be(true)
    end

    it "grava a desmarcação da solicitada e apaga o pedido dela (servidor)" do
      FactoryBot.create(
        :class_enrollment_request, enrollment_request: @pedido,
        course_class: @other_class, action: ClassEnrollmentRequest::INSERT,
        status: ClassEnrollmentRequest::REQUESTED
      )

      gravar(@effected_class)

      expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
      expect(@pedido.reload.class_enrollment_requests.map(&:course_class))
        .to eq([@effected_class])
    end
    it "mantém travada a adição já negada (controle)" do
      FactoryBot.create(
        :class_enrollment_request, enrollment_request: @pedido,
        course_class: @other_class, action: ClassEnrollmentRequest::INSERT,
        status: ClassEnrollmentRequest::INVALID
      )
      get "/enrollment/#{@enrollment.id}/enroll/2026-2"
      expect(response).to have_http_status(:ok)

      expect(locked?(@other_class)).to be(true)
    end

    it "mantém travada a remoção solicitada (controle)" do
      inscricao = FactoryBot.create(
        :class_enrollment, enrollment: @enrollment, course_class: @other_class,
        situation: ClassEnrollment::REGISTERED
      )
      FactoryBot.create(
        :class_enrollment_request, enrollment_request: @pedido,
        course_class: @other_class, class_enrollment: inscricao,
        action: ClassEnrollmentRequest::REMOVE,
        status: ClassEnrollmentRequest::REQUESTED
      )
      get "/enrollment/#{@enrollment.id}/enroll/2026-2"
      expect(response).to have_http_status(:ok)

      expect(locked?(@other_class)).to be(true)
    end
  end

  it "com a remoção aberta, a turma recusada segue livre (controle)" do
    janela(remocao_ate: 3.days.from_now)

    gravar(@effected_class, @conflicting_class)

    expect(locked?(@conflicting_class)).to be(false)
  end

  it "deixa desmarcar a adição solicitada sob demanda" do
    janela(remocao_ate: 1.day.ago)
    course = pedido_sob_demanda(ClassEnrollmentRequest::REQUESTED)
    get "/enrollment/#{@enrollment.id}/enroll/2026-2"
    expect(response).to have_http_status(:ok)

    expect(on_demand_checkbox(course)).to be_present
    expect(on_demand_locked?(course)).to be(false)
  end

  it "mantém travada a adição sob demanda já validada (controle)" do
    janela(remocao_ate: 1.day.ago)
    course = pedido_sob_demanda(ClassEnrollmentRequest::VALID)
    get "/enrollment/#{@enrollment.id}/enroll/2026-2"
    expect(response).to have_http_status(:ok)

    expect(on_demand_checkbox(course)).to be_present
    expect(on_demand_locked?(course)).to be(true)
  end
end
