# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A regra "só um orientador principal por matrícula" conta as orientações que a
# matrícula já tem no banco e acrescenta a que está sendo gravada só quando ela
# é nova (Advisement#enrollment_has_main_advisor). A orientação já gravada que
# muda de matrícula fica fora da conta da matrícula de destino.
RSpec.describe "Troca da matricula de uma orientacao", type: :request do
  before(:each) do
    FactoryBot.create(:custom_variable, variable: "enable_advisor_accreditation_validation", value: "no")
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-orientacao@ic.uff.br", "Adm")
    @origem = FactoryBot.create(:enrollment)
    @destino = FactoryBot.create(:enrollment)
    @orientacao = FactoryBot.create(:advisement, enrollment: @origem, main_advisor: true)
  end

  def parametros(matricula, professor)
    { record: { professor: professor.id, enrollment: matricula.id, main_advisor: "1" } }
  end

  def mudar_para_destino
    patch advisement_path(@orientacao), params: parametros(@destino, @orientacao.professor)
  end

  def principais_do_destino
    Advisement.where(enrollment_id: @destino.id, main_advisor: true).count
  end

  # Controles do cenário: a troca funciona, e a regra vale para orientação nova.
  it "grava a troca para matricula sem orientador" do
    mudar_para_destino

    expect(@orientacao.reload.enrollment).to eq(@destino)
  end

  it "recusa criar o segundo orientador principal" do
    FactoryBot.create(:advisement, enrollment: @destino, main_advisor: true)

    post advisements_path, params: parametros(@destino, FactoryBot.create(:professor))

    expect(principais_do_destino).to eq(1)
  end

  it "recusa a troca que deixa a matricula com dois orientadores principais", pending: "issue #810" do
    FactoryBot.create(:advisement, enrollment: @destino, main_advisor: true)

    mudar_para_destino

    expect(principais_do_destino).to eq(1)
    expect(@orientacao.reload.enrollment).to eq(@origem)
  end
end
