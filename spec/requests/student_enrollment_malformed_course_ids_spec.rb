# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# course_ids chega como disciplina => { selected, professor }. Em outro formato,
# o permit deixa passar a lista de linhas, e a conversão para par
# disciplina/dados levanta TypeError. A linha sem o id da disciplina é recusada
# como pedido fora da oferta.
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

  it "não responde erro interno à lista de linhas", pending: "issue #817" do
    submit([{ selected: "1", professor: @first.id.to_s }])

    expect(response.status).to be < 500
    expect(CourseClass.count).to eq(0)
  end

  it "recusa a linha sem o id da disciplina" do
    submit(selected: "1", professor: @first.id.to_s)

    expect(response).to have_http_status(:ok)
    expect(flash[:alert]).to eq(I18n.t("student_enrollment.enroll.errors.not_offered"))
    expect(CourseClass.count).to eq(0)
  end
end
