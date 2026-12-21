# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A caixa de erros (#errorExplanation) das tres telas publicas da selecao:
# inscricao, carta e pre-visualizacao de formulario. Cada ramo da caixa em cada
# tela: sem erro e sem alerta, so o alerta, erro de campo do formulario (sai so
# a mensagem), erro de outro atributo (sai a mensagem completa), a contagem do
# titulo e o aviso de escolher o arquivo de novo, no lugar em que cada tela o
# poe (como ultimo item da lista, nas tres).
RSpec.describe "Caixa de erros das telas publicas da selecao", type: :request do
  include AdmissionsScenarioHelpers

  let(:aviso) { I18n.t("admissions.apply.edit.upload_notice") }
  let(:alerta) { "Alerta zzdoalerta" }
  let(:corpo) { I18n.t("errors.template.body") }

  def caixa
    Nokogiri::HTML(response.body).at_css("#errorExplanation")
  end

  def itens
    caixa.css("li").map { |item| item.text.strip }
  end

  def titulo
    caixa.at_css("h2").text
  end

  # O alerta chega pelo flash (o redirecionamento anterior o poe la); aqui ele
  # e posto na propria requisicao, para o exemplo nao depender de outra tela.
  def com_alerta(controller, acao)
    allow_any_instance_of(controller).to receive(acao).and_wrap_original do |original, *args|
      original.receiver.flash.now[:alert] = alerta
      original.call(*args)
    end
  end

  def arquivo_de(bytes)
    tmp = Tempfile.new(["zzanexo", ".pdf"])
    tmp.binmode
    tmp.write("0" * bytes)
    tmp.rewind
    Rack::Test::UploadedFile.new(tmp.path, "application/pdf")
  end

  describe "inscricao" do
    before(:each) do
      @template = create_admission_template("Inscricao", {
        "Dado" => { field_type: Admissions::FormField::STRING, configuration: { required: true } },
        "Anexo" => Admissions::FormField::FILE,
      })
      @process = FactoryBot.create(
        :admission_process, name: "Mestrado", simple_url: "caixa-inscricao", form_template: @template,
        require_session: false, start_date: Date.current - 10.days, end_date: Date.current + 10.days,
        edit_date: Date.current + 20.days
      )
      CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
    end

    def campos(dado, anexo: nil)
      @template.fields.order(:id).each_with_index.to_h do |campo, i|
        entrada = { form_field_id: campo.id }
        entrada[:value] = dado if campo.name == "Dado"
        entrada[:file] = anexo if campo.name == "Anexo" && anexo
        [i.to_s, entrada]
      end
    end

    def inscrever(dado, email: "pessoa@example.com", anexo: nil)
      post admission_apply_index_path(admission_id: @process.simple_id), params: { record: {
        name: "Pessoa", email: email,
        filled_form_attributes: { enable_submission: "1", fields_attributes: campos(dado, anexo: anexo) },
      } }
    end

    it "nao mostra a caixa sem erro e sem alerta" do
      get new_admission_apply_path(admission_id: @process.simple_id)

      expect(response).to have_http_status(:ok)
      expect(caixa).to be_nil
    end

    it "mostra so o alerta" do
      com_alerta(Admissions::ApplyController, :new)

      get new_admission_apply_path(admission_id: @process.simple_id)

      expect(titulo).to eq(I18n.t("errors.admissions.invalid_basic", count: 1))
      expect(caixa.at_css("p").text).to eq(corpo)
      expect(itens).to eq([alerta])
    end

    it "mostra so a mensagem do erro de campo do formulario" do
      inscrever("")

      expect(titulo).to eq(I18n.t("errors.admissions.invalid_basic", count: 1))
      expect(caixa.at_css("p").text).to eq(corpo)
      expect(itens).to eq(["Dado #{I18n.t("errors.messages.blank")}"])
    end

    it "mostra a mensagem completa do erro de outro atributo" do
      inscrever("dado", email: "sem-arroba")

      esperado = "#{Admissions::AdmissionApplication.human_attribute_name(:email)} #{I18n.t("errors.messages.invalid")}"
      expect(titulo).to eq(I18n.t("errors.admissions.invalid_basic", count: 1))
      expect(itens).to eq([esperado])
    end

    it "conta o alerta e os erros no titulo, o alerta primeiro" do
      com_alerta(Admissions::ApplyController, :create)

      inscrever("", email: "sem-arroba")

      expect(titulo).to eq(I18n.t("errors.admissions.invalid_basic", count: 3))
      expect(itens.size).to eq(3)
      expect(itens.first).to eq(alerta)
      expect(itens).to include("Dado #{I18n.t("errors.messages.blank")}")
    end

    it "nao poe o aviso de reenvio quando o anexo e retido" do
      inscrever("", anexo: arquivo_de(512.kilobytes))

      expect(itens).to eq(["Dado #{I18n.t("errors.messages.blank")}"])
      expect(titulo).to eq(I18n.t("errors.admissions.invalid_basic", count: 1))
    end

    it "poe o aviso de reenvio por ultimo na lista quando o anexo e descartado" do
      inscrever("", anexo: arquivo_de(2.megabytes))

      expect(itens.size).to eq(3)
      expect(itens.first).to eq("Dado #{I18n.t("errors.messages.blank")}")
      expect(itens.last).to eq(aviso)
      expect(titulo).to eq(I18n.t("errors.admissions.invalid_basic", count: 2))
    end

    it "nao poe o aviso sem arquivo descartado" do
      inscrever("")

      expect(response.body).not_to include(aviso)
    end
  end

  # O formulario de fase do candidato vai no mesmo envio da inscricao, e o erro
  # de campo dele tem o atributo com o prefixo da associacao
  # (results.filled_form.fields...): sai so com a mensagem, como o do
  # formulario principal. Os demais atributos da inscricao saem completos.
  describe "inscricao com formulario de fase" do
    before(:each) do
      template = create_admission_template("Inscricao", {
        "Nome social" => Admissions::FormField::STRING,
        "Historico" => {
          field_type: Admissions::FormField::SCHOLARITY,
          configuration: { values: ["Graduacao"], statuses: ["Completo"], scholarity_level_required: true },
        },
      })
      letter_template = FactoryBot.create(:form_template, name: "Carta", template_type: "Carta de Recomendação")
      @process = FactoryBot.create(
        :admission_process, name: "Mestrado", simple_url: "caixa-fase-#{SecureRandom.hex(4)}",
        form_template: template, letter_template: letter_template, min_letters: 0, max_letters: 2,
        start_date: Date.current - 40.days, end_date: Date.current - 10.days, edit_date: Date.current + 5.days
      )
      @phase = add_phase(@process, 1,
        candidate_form: create_admission_template("Documentos", {
          "Telefone" => { field_type: Admissions::FormField::STRING, configuration: { required: true } },
          "Comprovante" => Admissions::FormField::FILE,
          "Historico da fase" => {
            field_type: Admissions::FormField::SCHOLARITY,
            configuration: { values: ["Graduacao"], statuses: ["Completo"] },
          },
        })
      )
      @application = create_application(
        @process, admission_phase: @phase, fields: { "Nome social" => "Ana", "Historico" => "" }
      )
      @candidate = create_phase_result(
        @application, @phase, Admissions::AdmissionPhaseResult::CANDIDATE,
        filled: false, fields: { "Telefone" => "1234", "Comprovante" => "", "Historico da fase" => "" }
      )
      CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
    end

    def campo_da_fase(nome)
      @candidate.filled_form.fields.joins(:form_field).find_by!(form_field: { name: nome })
    end

    def campo_principal(nome)
      @application.filled_form.fields.joins(:form_field).find_by!(form_field: { name: nome })
    end

    def enviar_fase(campos, principal: nil, **extra)
      record = { results_attributes: { "0" => {
        id: @candidate.id, admission_phase_id: @phase.id,
        mode: Admissions::AdmissionPhaseResult::CANDIDATE,
        filled_form_attributes: {
          id: @candidate.filled_form.id, enable_submission: "1", fields_attributes: campos
        }
      } } }.merge(extra)
      record[:filled_form_attributes] = principal if principal
      put admission_apply_path(admission_id: @process.simple_id, id: @application.token), params: { record: record }
    end

    it "mostra so a mensagem do campo obrigatorio do formulario de fase" do
      enviar_fase({ "0" => { id: campo_da_fase("Telefone").id, value: "" } })

      expect(itens).to eq(["Telefone #{I18n.t("errors.messages.blank")}"])
    end

    it "mostra so a mensagem do arquivo acima do limite do formulario de fase" do
      enviar_fase({ "0" => { id: campo_da_fase("Comprovante").id, file: arquivo_de(2.megabytes) } })

      expect(itens.first).to eq("Comprovante não pode ser maior do que 1MB")
      expect(itens.size).to eq(2)
      expect(itens.last).to eq(aviso)
    end

    it "mostra so a mensagem do erro da escolaridade do formulario de fase" do
      enviar_fase({ "0" => {
        id: campo_da_fase("Historico da fase").id, scholarities_attributes: { "0" => { start_date: "xx" } }
      } })

      expect(itens.size).to eq(1)
      expect(itens.first).to start_with("Formato de data")
    end

    # Controle: o formulario principal, no mesmo envio, ja saia so com a mensagem.
    it "mostra so a mensagem do erro da escolaridade do formulario principal" do
      @phase.update!(candidate_can_edit: true)
      put admission_apply_path(admission_id: @process.simple_id, id: @application.token), params: { record: {
        filled_form_attributes: {
          id: @application.filled_form.id, enable_submission: "1",
          fields_attributes: { "0" => {
            id: campo_principal("Historico").id, scholarities_attributes: { "0" => { start_date: "xx" } }
          } }
        }
      } }

      expect(itens).to include(satisfy { |item| item.start_with?("Formato de data") })
      expect(itens.join).not_to include("Filled form fields")
    end

    # Controle: o erro da carta de recomendacao tem o nome legivel do atributo.
    it "mostra o nome legivel do atributo no erro da carta de recomendacao" do
      @phase.update!(candidate_can_edit: true)
      put admission_apply_path(admission_id: @process.simple_id, id: @application.token), params: { record: {
        letter_requests_attributes: { "0" => { name: "Recomendador", email: "ruim" } }
      } }

      nome = Admissions::AdmissionApplication.human_attribute_name("letter_requests.email")
      expect(itens).to include("#{nome} #{I18n.t("errors.messages.invalid")}")
    end
  end

  describe "carta" do
    before(:each) do
      @letter_template = FactoryBot.create(:form_template, name: "Carta", template_type: "Carta de Recomendação")
      @campo = FactoryBot.create(
        :form_field, form_template: @letter_template, name: "Avaliacao",
        configuration: { required: true }.to_json
      )
      @arquivo = FactoryBot.create(
        :form_field, form_template: @letter_template, name: "Anexo", order: 2,
        field_type: Admissions::FormField::FILE, configuration: "{}"
      )
      @process = FactoryBot.create(
        :admission_process, simple_url: "caixa-carta", letter_template: @letter_template,
        start_date: Date.current - 10.days, end_date: Date.current + 10.days
      )
      application = FactoryBot.create(:admission_application, admission_process: @process, name: "Candidata")
      @carta = FactoryBot.create(
        :letter_request, admission_application: application, name: "Recomendador",
        filled_form: FactoryBot.create(:filled_form, form_template: @letter_template, is_filled: false)
      )
      CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
    end

    def carta_path
      admission_letter_path(admission_id: @process.simple_id, id: @carta.access_token)
    end

    def enviar(avaliacao, email: @carta.email, anexo: nil)
      anexo_campo = { form_field_id: @arquivo.id }
      anexo_campo[:file] = anexo if anexo
      put carta_path, params: { record: {
        name: @carta.name, email: email,
        filled_form_attributes: {
          id: @carta.filled_form.id, enable_submission: "1",
          fields_attributes: {
            "0" => { form_field_id: @campo.id, value: avaliacao },
            "1" => anexo_campo,
          },
        },
      } }
    end

    it "nao mostra a caixa sem erro e sem alerta" do
      get carta_path

      expect(response).to have_http_status(:ok)
      expect(caixa).to be_nil
    end

    it "mostra so o alerta" do
      com_alerta(Admissions::LettersController, :show)

      get carta_path

      expect(titulo).to eq(I18n.t("errors.admissions.invalid_letter_errors", count: 1))
      expect(caixa.at_css("p").text).to eq(corpo)
      expect(itens).to eq([alerta])
    end

    it "mostra so a mensagem do erro de campo do formulario" do
      enviar("")

      expect(titulo).to eq(I18n.t("errors.admissions.invalid_letter_errors", count: 1))
      expect(caixa.at_css("p").text).to eq(corpo)
      expect(itens).to eq(["Avaliacao #{I18n.t("errors.messages.blank")}"])
    end

    it "mostra a mensagem completa do erro de outro atributo" do
      enviar("Recomendo", email: "sem-arroba")

      esperado = "#{Admissions::LetterRequest.human_attribute_name(:email)} #{I18n.t("errors.messages.invalid")}"
      expect(titulo).to eq(I18n.t("errors.admissions.invalid_letter_errors", count: 1))
      expect(itens).to eq([esperado])
    end

    it "conta o alerta e os erros no titulo, o alerta primeiro" do
      com_alerta(Admissions::LettersController, :update)

      enviar("", email: "sem-arroba")

      expect(titulo).to eq(I18n.t("errors.admissions.invalid_letter_errors", count: 3))
      expect(itens.size).to eq(3)
      expect(itens.first).to eq(alerta)
      expect(itens).to include("Avaliacao #{I18n.t("errors.messages.blank")}")
    end

    it "nao poe o aviso de reenvio quando o anexo e retido" do
      enviar("", anexo: arquivo_de(512.kilobytes))

      expect(itens).to eq(["Avaliacao #{I18n.t("errors.messages.blank")}"])
      expect(titulo).to eq(I18n.t("errors.admissions.invalid_letter_errors", count: 1))
    end

    it "poe o aviso de reenvio por ultimo na lista quando o anexo e descartado" do
      enviar("", anexo: arquivo_de(2.megabytes))

      expect(itens.size).to eq(3)
      expect(itens.first).to eq("Avaliacao #{I18n.t("errors.messages.blank")}")
      expect(itens.last).to eq(aviso)
      expect(titulo).to eq(I18n.t("errors.admissions.invalid_letter_errors", count: 2))
    end

    it "nao poe o aviso sem arquivo descartado" do
      enviar("")

      expect(response.body).not_to include(aviso)
    end
  end

  describe "pre-visualizacao" do
    before(:each) do
      sign_in create_confirmed_user(
        [FactoryBot.create(:role_administrador)], "adm.caixa@ic.uff.br", "Adm"
      )
      @template = FactoryBot.create(:form_template, name: "Formulario Caixa")
      @campo = FactoryBot.create(
        :form_field, form_template: @template, name: "Motivacao",
        configuration: { required: true }.to_json
      )
      @arquivo = FactoryBot.create(
        :form_field, form_template: @template, name: "Anexo", order: 2,
        field_type: Admissions::FormField::FILE, configuration: "{}"
      )
      CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
    end

    def previsualizar(motivacao, anexo: nil)
      anexo_campo = { form_field_id: @arquivo.id }
      anexo_campo[:file] = anexo if anexo
      post preview_form_template_path(@template), params: { record: {
        form_template_id: @template.id,
        fields_attributes: {
          "0" => { form_field_id: @campo.id, value: motivacao },
          "1" => anexo_campo,
        },
      } }
    end

    # O formulario preenchido nao tem atributo proprio com erro fora de
    # fields: o erro entra no registro depois da validacao da acao.
    def com_erro_de_outro_atributo(alerta_tambem: false)
      allow_any_instance_of(Admissions::FormTemplatesController).to receive(:preview).and_wrap_original do |original, *args|
        original.receiver.flash.now[:alert] = alerta if alerta_tambem
        original.call(*args)
        original.receiver.instance_variable_get(:@filled_form).errors.add(:is_filled, "zzdooutro")
      end
    end

    it "nao mostra a caixa sem erro e sem alerta" do
      get preview_form_template_path(@template)

      expect(response).to have_http_status(:ok)
      expect(caixa).to be_nil
    end

    it "mostra so o alerta" do
      com_alerta(Admissions::FormTemplatesController, :preview)

      get preview_form_template_path(@template)

      expect(titulo).to eq(I18n.t("errors.admissions.invalid_basic", count: 1))
      expect(caixa.at_css("p").text).to eq(corpo)
      expect(itens).to eq([alerta])
    end

    it "mostra so a mensagem do erro de campo do formulario" do
      previsualizar("")

      expect(titulo).to eq(I18n.t("errors.admissions.invalid_basic", count: 1))
      expect(caixa.at_css("p").text).to eq(corpo)
      expect(itens).to eq(["Motivacao #{I18n.t("errors.messages.blank")}"])
    end

    it "mostra a mensagem completa do erro de outro atributo" do
      com_erro_de_outro_atributo

      previsualizar("Quero estudar")

      esperado = "#{Admissions::FilledForm.human_attribute_name(:is_filled)} zzdooutro"
      expect(titulo).to eq(I18n.t("errors.admissions.invalid_basic", count: 1))
      expect(itens).to eq([esperado])
    end

    it "conta o alerta e os erros no titulo, o alerta primeiro" do
      com_erro_de_outro_atributo(alerta_tambem: true)

      previsualizar("")

      expect(titulo).to eq(I18n.t("errors.admissions.invalid_basic", count: 3))
      expect(itens.size).to eq(3)
      expect(itens.first).to eq(alerta)
      expect(itens).to include("Motivacao #{I18n.t("errors.messages.blank")}")
    end

    it "poe o aviso de reenvio como ultimo item da lista" do
      previsualizar("", anexo: arquivo_de(512.kilobytes))

      expect(itens).to eq(["Motivacao #{I18n.t("errors.messages.blank")}", aviso])
      expect(Nokogiri::HTML(response.body).css("p.reupload-notice")).to be_empty
    end

    it "nao poe o aviso sem arquivo descartado" do
      previsualizar("")

      expect(response.body).not_to include(aviso)
    end
  end
end
