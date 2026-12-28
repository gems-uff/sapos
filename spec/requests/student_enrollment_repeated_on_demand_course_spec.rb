# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A página tem uma linha, com um professor, para cada disciplina sob demanda. O
# pedido segue a mesma regra: cada disciplina aparece uma vez, e o que foge
# disso é recusado inteiro, antes de abrir turma, porque não há como saber qual
# professor o aluno quis.
RSpec.describe "Uma escolha por disciplina sob demanda no pedido de inscrição", type: :request do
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
    @first, @second = Array.new(2) do
      FactoryBot.create(:professor).tap do |professor|
        FactoryBot.create(
          :advisement_authorization, professor: professor, level: level,
          start_date: Date.current - 1.day, end_date: nil
        )
      end
    end
  end

  def submit(course_ids, course_class_ids = [])
    post "/enrollment/#{@enrollment.id}/enroll/2026-2", params: {
      enrollment_request: {
        course_class_ids: [""] + course_class_ids.map(&:to_s), message: "", course_ids: course_ids
      },
    }
  end

  def chosen(professor)
    { selected: "1", professor: professor.id.to_s }
  end

  def not_chosen(professor)
    { selected: "0", professor: professor.id.to_s }
  end

  def expect_refused_without_opening_classes(classes: 0)
    expect(CourseClass.count).to eq(classes)
    expect(ClassEnrollmentRequest.count).to eq(0)
    expect(EnrollmentRequest.count).to eq(0)
    expect(response).to have_http_status(:ok)
    expect(flash[:alert]).to eq(I18n.t("student_enrollment.enroll.errors.not_offered"))
  end

  it "abre uma turma para a disciplina pedida (controle)" do
    submit(@course.id.to_s => chosen(@first))

    expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
    expect(CourseClass.pluck(:course_id, :professor_id)).to eq([[@course.id, @first.id]])
    expect(ClassEnrollmentRequest.count).to eq(1)
  end

  it "abre uma turma para cada disciplina, quando são duas (controle)" do
    other = FactoryBot.create(:course, course_type: @course.course_type)
    submit(@course.id.to_s => chosen(@first), other.id.to_s => chosen(@second))

    expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
    expect(CourseClass.pluck(:course_id, :professor_id))
      .to contain_exactly([@course.id, @first.id], [other.id, @second.id])
    expect(ClassEnrollmentRequest.count).to eq(2)
  end

  it "aceita a turma já aberta com a linha da disciplina desmarcada (controle)" do
    opened = FactoryBot.create(:course_class, course: @course, professor: @first, year: 2026, semester: 2)
    submit({ @course.id.to_s => not_chosen(@second) }, [opened.id])

    expect(response).to redirect_to(student_enrollment_path(@enrollment.id))
    expect(ClassEnrollmentRequest.pluck(:course_class_id)).to eq([opened.id])
    expect(CourseClass.count).to eq(1)
  end

  it "recusa a disciplina repetida" do
    submit(@course.id.to_s => chosen(@first), "0#{@course.id}" => chosen(@second))

    expect_refused_without_opening_classes
  end

  it "recusa a disciplina repetida, também com turma dela já aberta" do
    opened = FactoryBot.create(:course_class, course: @course, professor: @first, year: 2026, semester: 2)
    submit({ @course.id.to_s => chosen(@second) }, [opened.id])

    expect_refused_without_opening_classes(classes: 1)
  end

  it "recusa o pedido cuja disciplina não vem como a página a escreve" do
    submit("0#{@course.id}" => chosen(@first))

    expect_refused_without_opening_classes
  end

  it "recusa o pedido com duas turmas abertas da mesma disciplina" do
    opened = [@first, @second].map do |professor|
      FactoryBot.create(:course_class, course: @course, professor: professor, year: 2026, semester: 2)
    end
    submit({}, opened.map(&:id))

    expect_refused_without_opening_classes(classes: 2)
  end

  it "recusa o pedido inteiro quando uma das linhas não traz o id de uma disciplina" do
    submit(@course.id.to_s => chosen(@first), "#{@course.id}x" => chosen(@second))

    expect_refused_without_opening_classes
  end

  it "recusa o pedido inteiro mesmo que a linha fora da forma venha desmarcada" do
    submit(@course.id.to_s => chosen(@first), "0#{@course.id}" => not_chosen(@second))

    expect_refused_without_opening_classes
  end
end
