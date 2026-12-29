# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O CR é a soma de créditos * nota dividida pela soma dos créditos
# (Enrollment#gpr_by_semester e #total_gpr). Quando as disciplinas com nota somam
# zero crédito não há média (a divisão 0.0 / 0.0 daria "NaN"), e o documento sai
# sem CR, como o de quem ainda não tem disciplina que conte para ele.
RSpec.describe "CR de disciplinas que somam zero credito", type: :request do
  include_context "consulta somente-leitura na conexao do teste"

  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-cr-zero@ic.uff.br", "Adm")
    @matricula = FactoryBot.create(:enrollment, admission_date: Date.new(2020, 3, 1))
  end

  def aprovar_em_disciplina_de(creditos)
    tipo = FactoryBot.create(:course_type, has_score: true)
    turma = FactoryBot.create(
      :course_class, year: 2020, semester: 1,
      course: FactoryBot.create(:course, code: "DISCCR", course_type: tipo, credits: creditos)
    )
    FactoryBot.create(
      :class_enrollment, enrollment: @matricula, course_class: turma,
      situation: ClassEnrollment::APPROVED, grade: 90
    )
  end

  def boletim
    get grades_report_pdf_enrollment_path(@matricula, format: :pdf)
    expect(response).to have_http_status(:ok)
    pdf_representation(response.body)
  end

  # Controles do cenário.
  it "o boletim traz o CR da disciplina com credito" do
    aprovar_em_disciplina_de(4)

    expect(boletim).to include("DISCCR")
    expect(@matricula.total_gpr).to eq(90)
    expect(@matricula.gpr_by_semester(2020, 1)).to eq(90)
  end

  it "o boletim da disciplina de zero credito lista a disciplina" do
    aprovar_em_disciplina_de(0)

    expect(boletim).to include("DISCCR")
  end

  it "o boletim nao imprime NaN no lugar do CR" do
    aprovar_em_disciplina_de(0)

    expect(boletim).not_to include("NaN")
  end

  it "nao ha CR a calcular, nem do semestre nem total" do
    aprovar_em_disciplina_de(0)

    expect([@matricula.gpr_by_semester(2020, 1), @matricula.total_gpr]).to eq([nil, nil])
  end
end
