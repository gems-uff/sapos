# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Uma matrícula só tem um orientador principal, e a orientação que chega de outra
# matrícula conta na de destino como a que nasce nela. A de origem não é
# conferida: pode ficar sem orientador principal, como ao excluir a orientação.
RSpec.describe "Troca da matricula de uma orientacao", type: :request do
  before(:each) do
    FactoryBot.create(:custom_variable, variable: "enable_advisor_accreditation_validation", value: "no")
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-orientacao@ic.uff.br", "Adm")
    @origem = FactoryBot.create(:enrollment)
    @destino = FactoryBot.create(:enrollment)
    @orientacao = FactoryBot.create(:advisement, enrollment: @origem, main_advisor: true)
  end

  def parametros(matricula, professor, principal: true)
    { record: { professor: professor.id, enrollment: matricula.id, main_advisor: principal ? "1" : "0" } }
  end

  def editar(orientacao, matricula, **opcoes)
    patch advisement_path(orientacao), params: parametros(matricula, orientacao.professor, **opcoes)
  end

  def principais_do_destino
    Advisement.where(enrollment_id: @destino.id, main_advisor: true).count
  end

  def espera_recusa_por_segundo_principal
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(
      I18n.t!("activerecord.errors.models.advisement.main_advisor_uniqueness")
    )
    expect(principais_do_destino).to eq(1)
  end

  # Controle do cenário: a regra vale para orientação nova.
  it "recusa criar o segundo orientador principal" do
    FactoryBot.create(:advisement, enrollment: @destino, main_advisor: true)

    post advisements_path, params: parametros(@destino, FactoryBot.create(:professor))

    espera_recusa_por_segundo_principal
  end

  it "grava a troca para matricula sem orientador" do
    editar(@orientacao, @destino)

    expect(@orientacao.reload.enrollment).to eq(@destino)
  end

  it "recusa a troca que deixa a matricula com dois orientadores principais" do
    FactoryBot.create(:advisement, enrollment: @destino, main_advisor: true)

    editar(@orientacao, @destino)

    espera_recusa_por_segundo_principal
    expect(@orientacao.reload.enrollment).to eq(@origem)
  end

  it "grava a troca que chega como coorientacao" do
    FactoryBot.create(:advisement, enrollment: @destino, main_advisor: true)

    editar(@orientacao, @destino, principal: false)

    expect(@orientacao.reload).to have_attributes(enrollment: @destino, main_advisor: false)
    expect(principais_do_destino).to eq(1)
  end

  it "grava a troca que deixa a matricula de origem so com a coorientacao" do
    coorientacao = FactoryBot.create(:advisement, enrollment: @origem.reload, main_advisor: false)

    editar(@orientacao, @destino)

    expect(@orientacao.reload.enrollment).to eq(@destino)
    expect(@origem.reload.advisements).to eq([coorientacao])
  end

  it "grava a edicao que nao troca a matricula" do
    FactoryBot.create(:advisement, enrollment: @origem.reload, main_advisor: false)
    outro = FactoryBot.create(:professor)

    patch advisement_path(@orientacao), params: parametros(@origem, outro)

    expect(@orientacao.reload).to have_attributes(professor: outro, enrollment: @origem, main_advisor: true)
  end

  # O subformulário da matrícula não oferece trazer a orientação de outra, mas o
  # servidor aceita a linha com o id dela. Aqui a regra também é conferida pela
  # própria matrícula (Enrollment#enrollment_has_main_advisor).
  describe "pela linha de orientacao no formulario da matricula" do
    def editar_destino(*linhas)
      patch enrollment_path(@destino), params: { record: {
        enrollment_number: @destino.enrollment_number, student: @destino.student_id,
        level: @destino.level_id, enrollment_status: @destino.enrollment_status_id, obs: "editada",
        advisements: linhas.each_with_index.to_h { |linha, i| [(i + 1).to_s, linha] }
      } }
    end

    def linha(orientacao, principal: true)
      { id: orientacao.id, professor: orientacao.professor_id, main_advisor: principal ? "1" : "0" }
    end

    it "grava a troca para matricula sem orientador" do
      editar_destino(linha(@orientacao))

      expect(@destino.reload.obs).to eq("editada")
      expect(@orientacao.reload.enrollment).to eq(@destino)
    end

    it "recusa a troca que deixa a matricula com dois orientadores principais" do
      principal = FactoryBot.create(:advisement, enrollment: @destino, main_advisor: true)

      editar_destino(linha(principal), linha(@orientacao))

      espera_recusa_por_segundo_principal
      expect(@destino.reload.obs).not_to eq("editada")
      expect(@orientacao.reload.enrollment).to eq(@origem)
    end

    it "grava a troca que chega como coorientacao" do
      principal = FactoryBot.create(:advisement, enrollment: @destino, main_advisor: true)

      editar_destino(linha(principal), linha(@orientacao, principal: false))

      expect(@orientacao.reload).to have_attributes(enrollment: @destino, main_advisor: false)
      expect(principais_do_destino).to eq(1)
    end

    it "grava a edicao que nao troca a matricula" do
      principal = FactoryBot.create(:advisement, enrollment: @destino, main_advisor: true)
      coorientacao = FactoryBot.create(:advisement, enrollment: @destino.reload, main_advisor: false)

      editar_destino(linha(principal), linha(coorientacao, principal: false))

      expect(@destino.reload.obs).to eq("editada")
      expect(@destino.advisements).to contain_exactly(principal, coorientacao)
    end
  end
end
