# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #803: salvar a candidatura pela tela de edicao redirecionava para a
# lista com o endereco do candidato na query string (inputs visiveis dos campos
# compostos copiados pelo params_for). A URL fica em log e no historico do
# navegador. Aqui o envio e feito pela tela, com todos os compostos
# preenchidos, e a URL final nao pode trazer parametro nenhum.
RSpec.describe "Edição da candidatura pela equipe: URL depois de salvar",
  type: :feature, js: true do
  include AdmissionsScenarioHelpers

  before(:each) do
    login_as(create_confirmed_user([FactoryBot.create(:role_administrador)]))
    template = create_admission_template("Inscricao", {
      "Naturalidade" => Admissions::FormField::CITY,
      "Residencia" => Admissions::FormField::RESIDENCY
    })
    @process = create_closed_admission_process(template, simple_url: "url-#{SecureRandom.hex(4)}")
    @phase = add_phase(@process, 1)
    @application = create_application(@process, name: "Ana", email: "ana@example.com", admission_phase: @phase)
  end

  def edit_div
    "#as_admissions__admission_applications-#{@application.id}-edit-div"
  end

  def valor_gravado(nome)
    @application.reload.filled_form.fields.find { |f| f.form_field.name == nome }&.value
  end

  it "volta para a lista sem parâmetro de formulário na URL" do
    visit edit_admission_application_path(@application, override: true)
    expect(page).to have_selector(edit_div)
    within(edit_div) { check "Habilitar formulário nesta submissão" }

    find("#{edit_div} input[data-part='country']").set("Brasil")
    find("#{edit_div} input[data-part='state']").set("RJ")
    find("#{edit_div} input[data-part='city']").set("Niteroi")
    find("#{edit_div} input[data-part='street']").set("Rua Exemplo")
    find("#{edit_div} input[data-part='number']").set("10")

    within(find(edit_div).find(:xpath, "./ancestor::form")) do
      find("input[type='submit'][value='Atualizar']", visible: :all).click
    end

    expect(page).to have_no_selector(edit_div)
    uri = URI.parse(page.current_url)
    expect(uri.path).to eq admission_applications_path
    expect(uri.query).to be_nil
    # controle: o envio gravou o que foi digitado, então o cenário monta e salva
    expect(valor_gravado("Naturalidade")).to eq "Niteroi <$> RJ <$> Brasil"
    expect(valor_gravado("Residencia")).to eq "Rua Exemplo <$> 10"
  end
end
