# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
RSpec.describe "Valores de bolsa pelo subform de Tipo de Bolsa", type: :request do
  before(:each) do
    @role_administrador = FactoryBot.create(:role_administrador)
    @admin = create_confirmed_user([@role_administrador], "adm_valor_bolsa@ic.uff.br", "Administrador")
    @tipo = FactoryBot.create(:scholarship_type)
    @mestrado = FactoryBot.create(:level)
    @doutorado = FactoryBot.create(:level)
    sign_in @admin
  end

  def valor(nivel, inicio, fim, valor: "1500.50", id: nil)
    attrs = {
      level: nivel.id.to_s,
      value: valor,
      start_date: I18n.l(inicio),
      end_date: fim ? I18n.l(fim) : ""
    }
    attrs[:id] = id.to_s if id
    attrs
  end

  def atualizar_tipo(valores)
    put scholarship_type_path(@tipo), params: {
      record: {
        name: @tipo.name,
        scholarship_type_values: valores.each_with_index.to_h { |v, i| [v[:id] || "#{1000 + i}", v] }
      }
    }
  end

  describe "formulário do tipo de bolsa" do
    it "mostra o nome e as linhas de valores na edição" do
      FactoryBot.create(
        :scholarship_type_value, scholarship_type: @tipo, level: @mestrado,
        value: 1500, start_date: Date.new(2020, 1, 1), end_date: nil
      )

      get edit_scholarship_type_path(@tipo)
      html = Nokogiri::HTML(response.body)

      expect(html.css("input[name='record[name]']")).not_to be_empty
      expect(html.css("[name^='record[scholarship_type_values]'][name$='[value]']")).not_to be_empty
      expect(html.css("[name^='record[scholarship_type_values]'][name$='[start_date]']")).not_to be_empty
      ["Nível", "Data de início", "Data de fim"].each do |rotulo|
        expect(response.body).to include(rotulo)
      end
    end

    it "mostra o nome e o subform de valores na criação" do
      get new_scholarship_type_path
      html = Nokogiri::HTML(response.body)

      expect(html.css("input[name='record[name]']")).not_to be_empty
      expect(html.css("[id*='scholarship_type_values']")).not_to be_empty
    end
  end

  describe "visualização do tipo de bolsa" do
    it "lista os valores, com o término em branco e preenchido" do
      FactoryBot.create(
        :scholarship_type_value, scholarship_type: @tipo, level: @mestrado,
        value: 1500, start_date: Date.new(2020, 1, 1), end_date: Date.new(2024, 3, 1)
      )
      FactoryBot.create(
        :scholarship_type_value, scholarship_type: @tipo, level: @mestrado,
        value: 1800, start_date: Date.new(2024, 3, 1), end_date: nil
      )

      get scholarship_type_path(@tipo)
      html = Nokogiri::HTML(response.body)

      expect(response).to have_http_status(:ok)
      expect(html.css("table.showtable tbody.records tr.record").size).to eq(2)
      expect(response.body).to include("R$ 1.500,00", "R$ 1.800,00")
      expect(response.body).to include(I18n.l(Date.new(2024, 3, 1)))
    end

    it "mostra um traço quando o tipo não tem valores" do
      get scholarship_type_path(@tipo)

      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("listed-records-table")
    end
  end

  it "grava um valor por nível para o mesmo período" do
    atualizar_tipo([
      valor(@mestrado, Date.new(2024, 1, 1), nil),
      valor(@doutorado, Date.new(2024, 1, 1), nil, valor: "2200.00")
    ])

    expect(@tipo.scholarship_type_values.reload.map(&:level)).to contain_exactly(@mestrado, @doutorado)
  end

  it "grava um tipo novo só com o nome, ignorando a linha em branco do subform" do
    expect {
      post scholarship_types_path, params: { record: { name: "Tipo só com nome",
        scholarship_type_values: { "1000" => { level: "", value: "", start_date: "", end_date: "" } } } }
    }.to change(ScholarshipType, :count).by(1)
    expect(ScholarshipType.find_by(name: "Tipo só com nome").scholarship_type_values).to be_empty
  end

  describe "reajuste" do
    before(:each) do
      @vigente = FactoryBot.create(
        :scholarship_type_value, scholarship_type: @tipo, level: @mestrado,
        value: 1500, start_date: Date.new(2020, 1, 1), end_date: nil
      )
    end

    it "encerra o valor vigente e abre o novo no mesmo envio" do
      atualizar_tipo([
        valor(@mestrado, Date.new(2020, 1, 1), Date.new(2024, 3, 1), valor: "1500.00", id: @vigente.id),
        valor(@mestrado, Date.new(2024, 3, 1), nil, valor: "1800.00")
      ])

      expect(@vigente.reload.end_date).to eq(Date.new(2024, 3, 1))
      expect(@tipo.scholarship_type_values.reload.count).to eq(2)
      expect(@tipo.scholarship_type_values.on_date(Date.new(2024, 3, 1)).map(&:value)).to eq([BigDecimal("1800")])
    end

    it "recusa abrir o novo sem encerrar o vigente" do
      atualizar_tipo([
        valor(@mestrado, Date.new(2020, 1, 1), nil, valor: "1500.00", id: @vigente.id),
        valor(@mestrado, Date.new(2024, 3, 1), nil, valor: "1800.00")
      ])

      expect(@vigente.reload.end_date).to be_nil
      expect(@tipo.scholarship_type_values.reload.count).to eq(1)
    end
  end
end
