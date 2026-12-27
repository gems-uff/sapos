# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# A engrenagem de cada candidatura e a que configura todas respondem com
# JavaScript, que o navegador roda na página. Toda resposta tem de valer, não
# só a primeira: o que uma declara não pode impedir a seguinte.
RSpec.describe "Lista de candidaturas: ações avançadas", type: :feature, js: true do
  include AdmissionsScenarioHelpers

  before(:each) do
    login_as(create_confirmed_user([FactoryBot.create(:role_administrador)]))
    template = create_admission_template("Inscricao", { "Apelido" => Admissions::FormField::STRING })
    process = create_closed_admission_process(template, simple_url: "config-#{SecureRandom.hex(4)}")
    phase = add_phase(process, 1)
    @a = create_application(process, name: "Ana", admission_phase: phase)
    @b = create_application(process, name: "Bia", admission_phase: phase)
    visit admission_applications_path(
      admission_process_id: process.id, admission_phase_id: phase.id, simple_view: "1"
    )
  end

  def linha(application) = find("tr", text: application.name)

  def engrenagem(application)
    linha(application).find(".advanced-config").click
    wait_for_ajax
  end

  def configurar_todas
    click_link_and_wait I18n.t("active_scaffold.admissions/admission_application.configure_all.title")
  end

  it "controle: a primeira engrenagem mostra as ações da linha, e só dela" do
    expect(linha(@a)).to have_no_css(".edit-override", visible: true)
    engrenagem(@a)
    expect(linha(@a)).to have_css(".edit-override", visible: true)
    expect(linha(@b)).to have_no_css(".edit-override", visible: true)
  end

  it "o segundo clique na engrenagem esconde as ações da linha" do
    engrenagem(@a)
    expect(linha(@a)).to have_css(".edit-override", visible: true)
    engrenagem(@a)
    expect(linha(@a)).to have_no_css(".edit-override", visible: true)
    expect(linha(@a)).to have_css(".advanced-config.fa-cog")
  end

  it "a engrenagem de outra linha mostra as ações dela" do
    engrenagem(@a)
    engrenagem(@b)
    expect(linha(@b)).to have_css(".edit-override", visible: true)
  end

  it "configurar todas vale depois de uma engrenagem" do
    engrenagem(@a)
    configurar_todas
    expect(page).to have_css(".edit-override", visible: true, count: 2)
  end
end
