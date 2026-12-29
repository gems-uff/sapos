# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A tela de Matrículas edita as orientações em linhas de subformulário, e o
# orientador de cada linha é obrigatório. A regra da área de pesquisa roda na
# mesma validação que recusa a linha sem orientador, e tem de aceitar que ele
# não veio.
RSpec.describe "Matricula com linha de orientacao sem orientador", type: :request do
  before(:each) do
    FactoryBot.create(:custom_variable, variable: "enable_advisor_accreditation_validation", value: "no")
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-matricula@ic.uff.br", "Adm")
    @area = FactoryBot.create(:research_area)
    @da_area = FactoryBot.create(:professor, research_areas: [@area])
    @em_branco = "Orientador #{I18n.t("errors.messages.blank")}"
    @fora_da_area = I18n.t!("activerecord.errors.models.enrollment.research_area_different_from_professors")
  end

  def editar(matricula, linhas)
    patch enrollment_path(matricula), params: { record: {
      enrollment_number: matricula.enrollment_number, student: matricula.student_id,
      level: matricula.level_id, enrollment_status: matricula.enrollment_status_id,
      research_area: matricula.research_area_id.to_s, obs: "editada",
      advisements: linhas.each_with_index.to_h { |linha, i| [(i + 1).to_s, linha] }
    } }
  end

  def espera_recusa_por_orientador_em_branco(matricula)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(@em_branco)
    expect(matricula.reload.obs).not_to eq("editada")
  end

  # Controles do cenário.
  it "grava a edicao com o orientador preenchido" do
    matricula = FactoryBot.create(:enrollment, research_area: @area)

    editar(matricula, [{ professor: @da_area.id, main_advisor: "1" }])

    expect(matricula.reload.obs).to eq("editada")
    expect(matricula.advisements.map(&:professor)).to eq([@da_area])
  end

  it "recusa a linha sem orientador em matricula sem area de pesquisa" do
    matricula = FactoryBot.create(:enrollment)

    editar(matricula, [{ professor: "", main_advisor: "1" }])

    espera_recusa_por_orientador_em_branco(matricula)
  end

  it "recusa a linha sem orientador em matricula com area de pesquisa" do
    matricula = FactoryBot.create(:enrollment, research_area: @area)

    editar(matricula, [{ professor: "", main_advisor: "1" }])

    espera_recusa_por_orientador_em_branco(matricula)
    expect(response.body).not_to include(@fora_da_area)
  end

  it "recusa apagar o orientador da linha que ja existia" do
    matricula = FactoryBot.create(:enrollment, research_area: @area)
    orientacao = FactoryBot.create(:advisement, enrollment: matricula, professor: @da_area, main_advisor: true)

    editar(matricula, [{ id: orientacao.id, professor: "", main_advisor: "1" }])

    espera_recusa_por_orientador_em_branco(matricula)
    expect(orientacao.reload.professor).to eq(@da_area)
  end

  it "ainda confere a area dos orientadores preenchidos" do
    matricula = FactoryBot.create(:enrollment, research_area: @area)

    editar(matricula, [
      { professor: FactoryBot.create(:professor).id, main_advisor: "1" },
      { professor: "", main_advisor: "1" }
    ])

    espera_recusa_por_orientador_em_branco(matricula)
    expect(response.body).to include(@fora_da_area)
  end
end
