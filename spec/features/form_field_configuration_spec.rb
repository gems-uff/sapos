# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O editor da configuração do campo, montado em JavaScript a partir do tipo.
# Nenhum tipo oferece valor padrão nem texto de exemplo (#855).
RSpec.describe "Configuração do campo no modelo de formulário", type: :feature, js: true do
  include AdmissionsScenarioHelpers

  field = Admissions::FormField
  opcoes = { "values" => ["Opção fixa"] }
  # tipo => [configuração gravada, rótulos do editor]
  tipos = {
    field::STRING => [{}, ["Obrigatório"]],
    field::NUMBER => [{}, ["Obrigatório"]],
    field::DATE => [{}, ["Obrigatório"]],
    field::TEXT => [{}, ["Obrigatório", "Linhas", "Colunas"]],
    field::SELECT => [opcoes, ["Obrigatório", "Opções"]],
    field::RADIO => [opcoes, ["Obrigatório", "Exibir Verticalmente", "Opções"]],
    field::COLLECTION_CHECKBOX => [opcoes, ["Quantidade mínima", "Quantidade máxima", "Exibir Verticalmente", "Opções"]],
    field::SINGLE_CHECKBOX => [{}, []],
  }

  before(:each) do
    @template = create_admission_template("Inscricao", tipos.to_h { |tipo, (configuracao, _)|
      ["Campo #{tipo}", { field_type: tipo, configuration: configuracao }]
    })
    login_as(create_confirmed_user([FactoryBot.create(:role_coordenacao)]))
    visit edit_form_template_path(@template)
  end

  # Abre a configuração do campo e devolve a linha dela
  def configuracao_de(tipo)
    campo = @template.fields.find_by!(field_type: tipo)
    botao = find("input[name='record[fields][#{campo.id}][configuration]']", visible: :all)
      .find(:xpath, "./ancestor::tr[1]").find("a[id$='_config_toggle']")
    botao.click
    find("##{botao[:id].sub(/_toggle\z/, "_config")}")
  end

  it "mostra em cada tipo só as opções que ele tem" do
    rotulos = tipos.keys.index_with { |tipo| configuracao_de(tipo).all("dt", minimum: 0).map(&:text) }

    expect(rotulos).to eq(tipos.transform_values(&:last))
  end

  it "grava o que foi mudado" do
    within(configuracao_de(field::SELECT)) do
      check "Obrigatório"
      find("input[type='text'][value='Opção fixa']").fill_in(with: "Opção trocada")
    end
    click_button "Atualizar"
    expect(page).to have_no_css(".as_form.update")

    expect(@template.fields.find_by!(field_type: field::SELECT).config_hash).to eq("values" => ["Opção trocada"], "required" => true)
  end
end
