# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A gravação recusada, no navegador: a página volta com o motivo, com os
# formulários ainda abertos como a pessoa os deixou e funcionando, e com o que
# foi digitado no formulário fechado como texto para copiar. O que volta em
# cada tipo de campo e em cada recusa está em
# spec/requests/admissions/admission_application_refused_form_spec.rb e
# spec/requests/admissions/apply_refused_form_spec.rb.
RSpec.describe "Gravação recusada da candidatura: o que foi digitado volta", type: :feature, js: true do
  include AdmissionsScenarioHelpers

  field = Admissions::FormField
  marcacao = %q(9 <b>"ótimo"</b> & <script>document.title='x'</script>)

  before(:each) do
    @template = create_admission_template("Inscricao", {
      "Apelido" => { field_type: field::STRING, configuration: { required: true } },
      "Area" => { field_type: field::SELECT, configuration: { values: %w[Redes Bancos], default: "Redes", default_check: true } },
      "Turno" => { field_type: field::RADIO, configuration: { values: %w[Manhã Noite], default: "Manhã" } },
      "Idiomas" => { field_type: field::COLLECTION_CHECKBOX, configuration: { values: %w[Inglês Francês Alemão], maxselection: "2" } },
      "Nascimento" => field::DATE,
      "Extras" => field::GROUP,
      "Cidade" => field::CITY,
      "Comprovante" => field::FILE,
      "Formacao" => { field_type: field::SCHOLARITY, configuration: { values: %w[Graduação Mestrado], statuses: %w[Completo Incompleto] } },
    })
    @parecer = create_admission_template("Parecer", { "Nota" => field::STRING, "Motivo" => field::TEXT })
    @complemento = create_admission_template("Complemento", { "Projeto" => field::TEXT })
    @process = create_closed_admission_process(
      @template, simple_url: "recusa-#{SecureRandom.hex(4)}", staff_can_edit: true, require_session: false,
      edit_date: Date.current + 5.days, min_letters: 0, max_letters: 3,
      letter_template: create_admission_template("Carta", { "Opiniao" => field::TEXT }, template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER)
    )
    @primeira, @segunda = [1, 2].map do |ordem|
      add_phase(@process, ordem, name: "Etapa #{ordem}", member_form: @parecer, candidate_form: @complemento,
        can_edit_candidate: true, candidate_can_edit: true)
    end
    @membro = professor_user("recusa-membro@ic.uff.br")
    [@primeira, @segunda].each { |fase| add_committee(fase, [@membro]) }
    @application = create_application(@process, name: "Ana", fields: {
      "Apelido" => "Gravado", "Area" => "Redes", "Turno" => "Manhã", "Idiomas" => ["Alemão"], "Nascimento" => nil, "Cidade" => nil, "Formacao" => nil
    })
    gravada = @application.filled_form.fields.joins(:form_field).find_by!(form_field: { name: "Formacao" })
    @antiga = FactoryBot.create(:filled_form_field_scholarity, filled_form_field: gravada, level: "Graduação", institution: "Antiga", location: "Niterói, RJ")
    passar_para(@primeira)
  end

  def passar_para(fase)
    @application.update!(admission_phase: fase)
    fase.create_pendencies_for_candidate(@application)
  end

  def edit_div
    "#as_admissions__admission_applications-#{@application.id}-edit-div"
  end

  # Altera o formulário de inscrição inteiro: troca escolhas com valor padrão,
  # remove a formação gravada e acrescenta outra, e escolhe um arquivo.
  def preencher_inscricao
    fill_in "Apelido", with: "Digitado"
    select "Bancos", from: "Area"
    choose "Noite"
    uncheck "Alemão"
    check "Inglês"
    check "Francês"
    fill_in "Nascimento", with: "10/05/1998"
    find_field("Nascimento").send_keys(:escape)
    find("input[name='city'][placeholder='Cidade']", match: :first).set("Campos")
    find("input[type=file]", visible: :all).attach_file(Rails.root.join("spec/fixtures/user.png"))
    within(all(".scholarity", visible: true).first) { click_link "Remover formação" }
    click_link "Adicionar formação"
    all(".scholarity", visible: true).last.find("input.scholarity-institution").set("Nova")
  end

  def espera_inscricao_devolvida
    expect(page).to have_field("Apelido", with: "Digitado")
    expect(page).to have_select("Area", selected: "Bancos")
    expect(page).to have_checked_field("Noite")
    expect(page).to have_checked_field("Inglês")
    expect(page).to have_unchecked_field("Alemão", disabled: true)
    expect(page).to have_field("Nascimento", with: "10/05/1998")
    expect(find("input[name='city'][placeholder='Cidade']", match: :first).value).to eq("Campos")
    expect(page).to have_selector(".scholarity", count: 1, visible: true)
    expect(find("input.scholarity-institution").value).to eq("Nova")
    expect(page).to have_selector(".refused-files li", text: "Comprovante, em Candidatura")
  end

  def espera_inscricao_gravada
    campos = Admissions::FilledForm.find(@application.filled_form_id).to_fields_hash
    expect(campos.slice("Apelido", "Area", "Turno", "Nascimento").transform_values(&:value))
      .to eq("Apelido" => "Digitado", "Area" => "Bancos", "Turno" => "Noite", "Nascimento" => "10/05/1998")
    expect(campos["Idiomas"].list.reject(&:blank?)).to match_array(%w[Inglês Francês])
    expect(campos["Cidade"].value).to include("Campos")
    expect(campos["Formacao"].scholarities.map(&:institution)).to eq(["Nova"])
    expect(campos["Comprovante"].file).to be_present
  end

  def dados
    [Admissions::FilledForm, Admissions::FilledFormField, Admissions::FilledFormFieldScholarity, Admissions::LetterRequest,
     Admissions::AdmissionPhaseEvaluation, Admissions::AdmissionPhaseResult].map { |modelo| modelo.order(:id).map(&:attributes) }
  end

  # O texto aparece como foi digitado, sem virar marcação.
  def espera_na_area(nome, texto)
    within(".refused-submission") do
      expect(page).to have_content(nome)
      expect(page).to have_content(texto)
      expect(page).to have_no_selector("script, dd b", visible: :all)
    end
    expect(page.title).not_to eq("x")
  end

  def atualizar
    find(edit_div).find(:xpath, "./ancestor::form").find("input[type='submit'][value='Atualizar']").click
  end

  ["na lista", "em página inteira"].each do |onde|
    it "à comissão, com a edição aberta #{onde}" do
      login_as(@membro)
      if onde == "na lista"
        visit admission_applications_path(admission_process_id: @process.id, admission_phase_id: @primeira.id, simple_view: "1")
        within(find("tr", text: "Ana")) { find("a.edit:has(i.fa-pencil)").click }
      else
        visit edit_admission_application_path(@application)
      end
      within(edit_div) do
        preencher_inscricao
        fill_in "Nota", with: marcacao
        fill_in "Motivo", with: "Linha um\nLinha dois"
      end
      passar_para(@segunda)
      antes = dados
      atualizar

      expect(page).to have_content(I18n.t("activerecord.errors.models.admissions/admission_application.update_closed_form"))
      espera_na_area("Etapa 1 (recusa-membro)", marcacao)
      expect(page).to have_selector(".refused-submission dd", text: "Linha um\nLinha dois")
      expect(dados).to eq(antes)
      within(edit_div) { expect(page).to have_field("Nota", with: "") }
      within(".as_form.update") do
        espera_inscricao_devolvida
        find("input[type=file]", visible: :all).attach_file(Rails.root.join("spec/fixtures/user.png"))
        fill_in "Nota", with: "7"
      end
      atualizar

      expect(page).to have_no_selector(edit_div)
      espera_inscricao_gravada
      gravadas = @application.evaluations.reload.map { |parecer| [parecer.admission_phase, parecer.filled_form.to_fields_hash["Nota"]&.value.presence] }
      expect(gravadas).to match_array([[@primeira, nil], [@segunda, "7"]])
    end
  end

  it "na edição total, com o formulário devolvido habilitado e o da fase desfeita na área" do
    passar_para(@segunda)
    login_as(create_confirmed_user([FactoryBot.create(:role_administrador)], "recusa-gestor@ic.uff.br", "Gestor"))
    visit admission_applications_path(admission_process_id: @process.id, admission_phase_id: @segunda.id, simple_view: "1")
    within(find("tr", text: "Ana")) do
      find(".advanced-config").click
      find(".edit-override").click
    end
    caixas = "Habilitar formulário nesta submissão"
    within(edit_div) do
      all(:checkbox, caixas).first.check
      preencher_inscricao
      all(:checkbox, caixas).last.check
      all("input[id$='value'][name*='evaluations_attributes'], input[type=text][name*='evaluations_attributes']").last.set(marcacao)
    end
    @application.undo_consolidation
    atualizar

    expect(page).to have_content(I18n.t("activerecord.errors.models.admissions/admission_application.update_closed_form"))
    espera_na_area("Etapa 2 (recusa-membro)", marcacao)
    within(".as_form.update") do
      espera_inscricao_devolvida
      expect(all(:checkbox, caixas).map(&:checked?)).to eq([true, false, false])
      find("input[type=file]", visible: :all).attach_file(Rails.root.join("spec/fixtures/user.png"))
    end
    atualizar

    expect(page).to have_no_selector(edit_div)
    espera_inscricao_gravada
  end

  describe "ao candidato" do
    def abrir
      visit edit_admission_apply_path(admission_id: @process.simple_id, id: @application.token)
    end

    def enviar
      find("#submit").click
    end

    it "com a página aberta antes de a inscrição passar de fase" do
      abrir
      preencher_inscricao
      click_link "Adicionar carta"
      find("#letters input[name$='[name]']").set("Recomendador")
      find("#letters input[name$='[email]']").set("rec@example.com")
      fill_in "Projeto", with: marcacao
      passar_para(@segunda)
      antes = dados
      enviar

      expect(page).to have_content(I18n.t("errors.admissions.closed_form"))
      espera_na_area("Etapa 1 (Candidato)", marcacao)
      expect(dados).to eq(antes)
      expect(page).to have_field("Projeto", with: "")
      espera_inscricao_devolvida
      expect(find("#letters input[name$='[name]']").value).to eq("Recomendador")
      find("input[type=file]", visible: :all).attach_file(Rails.root.join("spec/fixtures/user.png"))
      fill_in "Projeto", with: "Projeto da segunda"
      enviar

      expect(page).to have_content("Inscrição editada com sucesso")
      espera_inscricao_gravada
      expect(@application.letter_requests.reload.map(&:email)).to eq(["rec@example.com"])
    end

    { "arquivo" => { field_type: field::FILE },
      "foto" => { field_type: field::STUDENT_FIELD, configuration: JSON.dump(field: "photo") } }.each do |tipo, atributos|
      describe "com a remoção de #{tipo} pedida" do
        before(:each) do
          campo = @template.fields.find_by!(name: "Comprovante")
          campo.update!(atributos)
          @gravado = @application.filled_form.fields.find_or_create_by!(form_field: campo)
          @gravado.update!(file: Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/user.png")))
          abrir
          click_link "Remover #{tipo}"
          fill_in "Projeto", with: "Projeto da primeira"
          passar_para(@segunda)
          enviar
          expect(page).to have_selector(".refused-submission")
        end

        # O campo como o clique em "Remover" o deixa: o arquivo sai da vista e
        # dá lugar à escolha de outro.
        def espera_remocao_marcada(tipo)
          expect(page).to have_selector("input[type=file]", visible: true, count: 1)
          expect(page).to have_no_link("Remover #{tipo}")
          expect(page).to have_link("Webcam") if tipo == "foto"
        end

        it "volta marcada, e enviar de novo remove" do
          espera_remocao_marcada(tipo)
          enviar

          expect(page).to have_content("Inscrição editada com sucesso")
          expect(Admissions::FilledFormField.find(@gravado.id).file).to be_blank
        end

        it "volta marcada, e outro arquivo escolhido fica no lugar" do
          espera_remocao_marcada(tipo)
          find("input[type=file]").attach_file(Rails.root.join("spec/fixtures/user.png"))
          enviar

          expect(page).to have_content("Inscrição editada com sucesso")
          expect(Admissions::FilledFormField.find(@gravado.id).file).to be_present
        end
      end
    end

    it "sem formulário aberto, na página da inscrição" do
      abrir
      fill_in "Apelido", with: "Digitado"
      fill_in "Projeto", with: marcacao
      @segunda.update!(candidate_form: nil, candidate_can_edit: false)
      @process.update!(edit_date: Date.current - 1.day)
      passar_para(@segunda)
      enviar

      expect(page).to have_content(I18n.t("errors.admissions.closed_process"))
      espera_na_area("Etapa 1 (Candidato)", marcacao)
      within(".refused-submission") { expect(page).to have_content("Digitado") }
      expect(page).to have_no_selector("#apply_form")
    end
  end

  # A seção recolhida e a validação do navegador, na página devolvida.
  it "a página devolvida recolhe seção e confere os campos obrigatórios" do
    visit edit_admission_apply_path(admission_id: @process.simple_id, id: @application.token)
    fill_in "Apelido", with: "Digitado"
    fill_in "Projeto", with: "Projeto da primeira"
    passar_para(@segunda)
    find("#submit").click
    expect(page).to have_selector(".refused-submission")

    fill_in "Apelido", with: ""
    first("a.visibility-toggle", text: "Ocultar").click
    expect(page).to have_no_field("Apelido")
    find("#submit").click

    expect(page).to have_field("Apelido", with: "")
    expect(page).to have_selector("#apply_form")
  end
end
