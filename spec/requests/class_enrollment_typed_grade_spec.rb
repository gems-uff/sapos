# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A nota digitada é separada na vírgula ou no ponto e vira
# "inteiro * 10 + decimais" (ClassEnrollment#grade=): com duas casas, 6.25 vira
# 60 + 25 = 85, ou seja, 8,5; e o que não é número vira zero. Os exemplos não
# escolhem entre arredondar e recusar a segunda casa: cobram só o que vale nas
# duas saídas, que é não gravar uma nota diferente da digitada.
RSpec.describe "Nota digitada pelo professor da turma", type: :request do
  before(:each) do
    FactoryBot.create(:custom_variable, variable: "professor_login_can_post_grades", value: "yes_all_semesters")
    professor = FactoryBot.create(:professor, email: "prof-nota-digitada@ic.uff.br")
    curso = FactoryBot.create(:course, course_type: FactoryBot.create(:course_type, has_score: true))
    turma = FactoryBot.create(:course_class, course: curso, professor: professor)
    @inscricao = FactoryBot.create(:class_enrollment, course_class: turma)
    sign_in create_confirmed_user(
      [FactoryBot.create(:role_professor)], "prof-nota-digitada@ic.uff.br", "Prof", professor: professor
    )
  end

  def lancar(nota, situacao)
    put class_enrollment_path(@inscricao), params: {
      record: { situation: situacao, grade: nota, disapproved_by_absence: "0" }
    }
    @inscricao.reload
  end

  # Controles do cenário.
  ["8.5", "8,5"].each do |nota|
    it "grava 8,5 quando se digita #{nota}" do
      expect(lancar(nota, ClassEnrollment::APPROVED).grade).to eq(85)
    end
  end

  it "recusa a nota abaixo da minima com a situacao Aprovado" do
    lancar("1.5", ClassEnrollment::APPROVED)

    expect(@inscricao).to have_attributes(grade: nil, situation: ClassEnrollment::REGISTERED)
  end

  it "nao grava 8,5 quando se digita 6.25", pending: "issue #808" do
    # 6,2 ou 6,3 se a segunda casa for arredondada; nada se for recusada.
    expect(lancar("6.25", ClassEnrollment::APPROVED).grade).to be_nil.or be_between(62, 63)
  end

  it "nao aprova com 6,0 quando se digita 1.50", pending: "issue #808" do
    lancar("1.50", ClassEnrollment::APPROVED)

    expect(@inscricao).to have_attributes(grade: nil, situation: ClassEnrollment::REGISTERED)
  end

  it "nao diz que 8.50 passa de 10", pending: "issue #808" do
    lancar("8.50", ClassEnrollment::APPROVED)

    expect(response.body).not_to include("deve ser menor ou igual a 10")
  end

  ["abc", ",", "-0.5"].each do |texto|
    it "nao grava nota quando se digita #{texto.inspect}", pending: "issue #808" do
      lancar(texto, ClassEnrollment::DISAPPROVED)

      expect(@inscricao).to have_attributes(grade: nil, situation: ClassEnrollment::REGISTERED)
    end
  end
end
