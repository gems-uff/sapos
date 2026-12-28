# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# No editor da configuração do campo, a consulta das opções é do administrador;
# a coordenação a vê, só para leitura, e edita o resto. A recusa do servidor
# está em spec/requests/admissions/form_field_sql_options_spec.rb.
RSpec.describe "Opções por SQL no editor do campo de formulário", type: :feature, js: true do
  include AdmissionsScenarioHelpers

  before(:each) do
    @sql = "SELECT name, name FROM countries"
    @template = create_admission_template("Inscricao", {
      "Com consulta" => {
        field_type: Admissions::FormField::SELECT, configuration: { "values_use_sql" => true, "values_sql" => @sql }
      },
      "Fixo" => { field_type: Admissions::FormField::SELECT, configuration: { "values" => ["Opção fixa"] } },
    })
    @with_sql, @plain = @template.fields.order(:order).to_a
  end

  def open_template(role)
    login_as(create_confirmed_user([FactoryBot.create(role)]))
    visit edit_form_template_path(@template)
  end

  # Abre a configuração do campo e devolve a linha dela
  def configuration_of(field)
    input = find("input[name='record[fields][#{field.id}][configuration]']", visible: :all)
    row = input.find(:xpath, "./ancestor::tr[1]")
    row.find("a[id$='_config_toggle']").click
    find("##{row.find("a[id$='_config_toggle']")[:id].sub(/_toggle\z/, "_config")}")
  end

  def save
    click_button "Atualizar"
    expect(page).to have_no_css(".as_form.update")
  end

  it "a coordenação vê a consulta sem poder mudá-la, e edita o resto" do
    open_template(:role_coordenacao)
    within(configuration_of(@with_sql)) do
      expect(page).to have_field("Popular opções com SQL", checked: true, disabled: true)
      expect(page).to have_css(".CodeMirror", text: @sql)
      find(".CodeMirror").click
      find(".CodeMirror textarea", visible: :all).send_keys("x")
      check "Obrigatório"
    end
    within(configuration_of(@plain)) do
      expect(page).to have_field("Popular opções com SQL", checked: false, disabled: true)
      find("input[type='text'][value='Opção fixa']").fill_in(with: "Opção trocada")
    end
    save

    expect(@with_sql.reload.config_hash).to eq("values_use_sql" => true, "values_sql" => @sql, "required" => true)
    expect(@plain.reload.config_hash).to eq("values" => ["Opção trocada"])
  end

  it "o administrador escreve a consulta (controle)" do
    open_template(:role_administrador)
    within(configuration_of(@plain)) do
      check "Popular opções com SQL"
      find(".CodeMirror").click
      find(".CodeMirror textarea", visible: :all).send_keys("SELECT 1")
    end
    save

    expect(@plain.reload.config_hash).to include("values_use_sql" => true, "values_sql" => "SELECT 1")
  end
end
