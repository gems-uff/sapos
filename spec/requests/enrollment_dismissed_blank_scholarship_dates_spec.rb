# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A matrícula valida junto o desligamento dela, e o desligamento compara as
# datas das alocações de bolsa que estão no formulário
# (ScholarshipDuration#continues_after_month_of?) e tem de aceitar a que não
# veio. A tela não oferece essas datas em branco: o pedido é montado fora dela.
RSpec.describe "Matricula desligada com data da alocacao de bolsa em branco", type: :request do
  before(:each) do
    FactoryBot.create(:custom_variable, variable: "enable_advisor_accreditation_validation", value: "no")
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-matricula@ic.uff.br", "Adm")
    nivel = FactoryBot.create(:level)
    @matricula = FactoryBot.create(:enrollment, level: nivel, admission_date: Date.new(2025, 1, 1))
    @bolsa = FactoryBot.create(:scholarship, level: nivel, start_date: Date.new(2020, 1, 1), end_date: Date.new(2030, 12, 1))
    @alocacao = FactoryBot.create(
      :scholarship_duration, scholarship: @bolsa, enrollment: @matricula,
      start_date: Date.new(2026, 4, 1), end_date: Date.new(2026, 6, 1)
    )
  end

  def desligar
    FactoryBot.create(:dismissal, enrollment: @matricula, date: Date.new(2026, 6, 1))
  end

  def data(campo, valor)
    { "#{campo}(3i)" => (valor ? "1" : ""), "#{campo}(2i)" => valor&.month.to_s, "#{campo}(1i)" => valor&.year.to_s }
  end

  # O formulário de matrícula com a linha da alocação e as datas dadas.
  def editar(inicio, fim)
    linha = { id: @alocacao.id, scholarship: @bolsa.id }.merge(data(:start_date, inicio), data(:end_date, fim))
    patch enrollment_path(@matricula), params: { record: {
      enrollment_number: @matricula.enrollment_number,
      scholarship_durations: { "0" => "", @alocacao.id.to_s => linha }
    } }
  end

  def espera_recusa_por_campo_em_branco
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("errors.messages.blank"))
    expect(@alocacao.reload.attributes.values_at("start_date", "end_date")).to eq([Date.new(2026, 4, 1), Date.new(2026, 6, 30)])
  end

  em_branco = {
    "a data de inicio" => [nil, Date.new(2026, 6, 1)],
    "a data limite" => [Date.new(2026, 4, 1), nil],
  }

  # Controles do cenário.
  it "grava a matricula desligada com as datas preenchidas" do
    desligar

    editar(Date.new(2026, 5, 1), Date.new(2026, 6, 1))

    expect(response).to have_http_status(:redirect)
    expect(@alocacao.reload.start_date).to eq(Date.new(2026, 5, 1))
  end

  em_branco.each do |campo, datas|
    it "recusa #{campo} em branco na matricula sem desligamento" do
      editar(*datas)

      espera_recusa_por_campo_em_branco
    end

    it "recusa #{campo} em branco na matricula desligada" do
      desligar

      editar(*datas)

      espera_recusa_por_campo_em_branco
    end
  end
end
