# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #605: na pre-visualizacao do template, campo obrigatorio comum (sem
# validacao propria; quem barra e o navegador) dentro de um grupo recolhido. O
# envio abre o grupo e a mensagem aparece no campo, como na inscricao.
RSpec.describe "Pré-visualização do template: validação em área recolhida", type: :feature, js: true do
  include AdmissionsScenarioHelpers
  include FilledFormValidationHelpers

  before(:each) do
    login_as(create_confirmed_user([FactoryBot.create(:role_administrador)]))
    template = create_admission_template("Inscricao", {
      "Outros dados" => Admissions::FormField::GROUP,
      "Apelido" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } },
    })
    visit preview_form_template_path(template)
  end

  it "controle: com o grupo aberto, o envio para no Apelido em branco" do
    find("#submit").click
    expect_foco_no_campo("Apelido")
    expect(page).to have_no_content(I18n.t("active_scaffold.admissions/form_template.preview.valid"))
  end

  it "com o grupo recolhido, o envio abre o grupo e mostra o Apelido em branco" do
    within(find("h5", text: "Outros dados")) { click_link "Ocultar" }
    expect(page).to have_no_field("Apelido", visible: true)
    find("#submit").click
    expect(page).to have_field("Apelido", visible: true)
    expect_foco_no_campo("Apelido")
    expect(page).to have_no_content(I18n.t("active_scaffold.admissions/form_template.preview.valid"))
  end
end
