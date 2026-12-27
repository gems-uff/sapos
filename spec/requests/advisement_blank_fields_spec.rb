# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Matrícula e orientador são obrigatórios, e a validação recusa a falta deles.
# Dois métodos do Advisement usam a associação sem conferir se ela veio: to_label,
# que a edição recusada chama ao redesenhar o formulário, e
# verify_research_area_with_advisors, que roda na própria validação.
RSpec.describe "Orientacao com campo obrigatorio em branco", type: :request do
  before(:each) do
    FactoryBot.create(:custom_variable, variable: "enable_advisor_accreditation_validation", value: "no")
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-orientacao@ic.uff.br", "Adm")
    @orientacao = FactoryBot.create(:advisement, main_advisor: true)
    @em_branco = I18n.t("errors.messages.blank")
  end

  def editar(**campos)
    patch advisement_path(@orientacao), params: { record: {
      professor: @orientacao.professor_id, enrollment: @orientacao.enrollment_id, main_advisor: "1"
    }.merge(campos) }
  end

  def criar_sem_orientador(matricula)
    post advisements_path, params: { record: { professor: "", enrollment: matricula.id, main_advisor: "1" } }
  end

  def espera_recusa_por_campo_em_branco
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(@em_branco)
  end

  # Controles do cenário.
  it "grava a edicao com os dois campos preenchidos" do
    outro = FactoryBot.create(:professor)

    editar(professor: outro.id)

    expect(@orientacao.reload.professor).to eq(outro)
  end

  it "recusa criar sem orientador em matricula sem area de pesquisa" do
    criar_sem_orientador(FactoryBot.create(:enrollment))

    espera_recusa_por_campo_em_branco
  end

  it "recusa a edicao com a matricula em branco", pending: "issue #811" do
    editar(enrollment: "")

    espera_recusa_por_campo_em_branco
  end

  it "recusa a edicao com o orientador em branco", pending: "issue #811" do
    editar(professor: "")

    espera_recusa_por_campo_em_branco
  end

  it "recusa criar sem orientador em matricula com area de pesquisa", pending: "issue #811" do
    criar_sem_orientador(FactoryBot.create(:enrollment, research_area: FactoryBot.create(:research_area)))

    espera_recusa_por_campo_em_branco
  end
end
