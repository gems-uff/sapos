# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# course_ids chega como disciplina => { selected, professor }. As linhas em outro
# formato -- em lista, ou sem o id da disciplina -- não dizem de que disciplina
# são, e o pedido é recusado inteiro, como pedido fora da oferta. O que não traz
# linha nenhuma é ignorado.
RSpec.describe "Disciplinas sob demanda em formato inesperado no envio", type: :request do
  before(:each) do
    level = FactoryBot.create(:level)
    student = FactoryBot.create(:student)
    @enrollment = FactoryBot.create(
      :enrollment, student: student, level: level,
      enrollment_status: FactoryBot.create(:enrollment_status, user: true)
    )
    sign_in create_confirmed_user(
      [FactoryBot.create(:role_aluno)], "aluno.sobdemanda@ic.uff.br", "Aluno", student: student
    )
    FactoryBot.create(
      :class_schedule, year: 2026, semester: 2,
      enrollment_start: 3.days.ago, enrollment_end: 3.days.from_now
    )
    @course = FactoryBot.create(:course, course_type: FactoryBot.create(:course_type, on_demand: true))
    @first = FactoryBot.create(:professor).tap do |professor|
      FactoryBot.create(
        :advisement_authorization, professor: professor, level: level,
        start_date: Date.current - 1.day, end_date: nil
      )
    end
  end

  def submit(course_ids)
    post "/enrollment/#{@enrollment.id}/enroll/2026-2", params: {
      enrollment_request: { course_class_ids: [""], message: "", course_ids: course_ids },
    }
  end

  it "grava o pedido no formato da página (controle)" do
    submit(@course.id.to_s => { selected: "1", professor: @first.id.to_s })

    expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
    expect(ClassEnrollmentRequest.count).to eq(1)
  end

  it "ignora course_ids que não é nem lista nem par (controle)" do
    submit("1")

    expect(response).to have_http_status(:ok)
    expect(CourseClass.count).to eq(0)
  end

  it "ignora a lista sem linha nenhuma (controle)" do
    submit([""])

    expect(response).to have_http_status(:ok)
    expect(flash[:alert]).to be_nil
    expect(CourseClass.count).to eq(0)
  end

  def expect_refused
    expect(response).to have_http_status(:ok)
    expect(flash[:alert]).to eq(I18n.t("student_enrollment.enroll.errors.not_offered"))
    expect(CourseClass.count).to eq(0)
    expect(EnrollmentRequest.count).to eq(0)
  end

  it "recusa a lista de linhas" do
    submit([{ selected: "1", professor: @first.id.to_s }])

    expect_refused
  end

  it "recusa a lista de linhas também quando nenhuma está marcada" do
    submit([{ selected: "0", professor: @first.id.to_s }])

    expect_refused
  end

  it "recusa a linha sem o id da disciplina" do
    submit(selected: "1", professor: @first.id.to_s)

    expect_refused
  end
end
