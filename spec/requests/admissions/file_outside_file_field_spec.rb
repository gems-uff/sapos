# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O envio de arquivo so vale em campo que guarda arquivo (arquivo e foto do
# aluno). Os formularios aceitam `file` em toda linha de campo, entao o campo de
# texto tambem recebia o arquivo, sem passar pela lista de extensoes. Cada porta
# que monta `fields_attributes` tem um exemplo com o arquivo no campo de texto
# (recusado, com a mensagem) e um controle com o mesmo envio no campo de arquivo.
RSpec.describe "Arquivo enviado fora de campo de arquivo", type: :request do
  include AdmissionsScenarioHelpers

  before(:each) do
    allow(Notifier).to receive(:send_emails)
    allow(ExceptionNotifier).to receive(:notify_exception)
  end

  # O identificador gravado e o hash do conteudo: dois envios com o mesmo
  # conteudo saem iguais, entao o arquivo "novo" leva bytes a mais para o exemplo
  # distinguir qual dos dois ficou.
  CONTEUDO_NOVO = "\nnovo".b

  after(:each) do
    @temporarios&.each(&:close!)
  end

  def arquivo(nome = "user.png", novo: false)
    caminho = Rails.root.join("spec/fixtures/user.png")
    if novo
      @temporarios ||= []
      @temporarios << Tempfile.new(["novo", ".png"], binmode: true)
      @temporarios.last.write(File.binread(caminho) + CONTEUDO_NOVO)
      @temporarios.last.flush
      caminho = @temporarios.last.path
    end
    Rack::Test::UploadedFile.new(caminho, "image/png", original_filename: nome.dup)
  end

  def identificador_do_novo
    "#{Digest::MD5.hexdigest(File.binread(Rails.root.join("spec/fixtures/user.png")) + CONTEUDO_NOVO)}.png"
  end

  def campo(formulario, nome)
    formulario.fields.joins(:form_field).find_by!(form_field: { name: nome })
  end

  def mensagem
    I18n.t("activerecord.errors.models.admissions/filled_form_field.file_not_accepted")
  end

  # anexo_junto: um arquivo válido no campo de arquivo, no mesmo envio.
  def entrada(formulario, nome, remove_file: nil, nome_do_arquivo: "user.png", anexo_junto: false)
    atributos = { id: campo(formulario, nome).id, value: "" }
    atributos[:remove_file] = remove_file if remove_file
    linhas = { "0" => atributos.merge(file: arquivo(nome_do_arquivo, novo: nome_do_arquivo == "novo.png")) }
    linhas["1"] = { id: campo(formulario, "Anexo").id, value: "", file: arquivo("user.png") } if anexo_junto
    linhas
  end

  # A linha antiga: arquivo gravado em campo de texto, como a porta deixava antes.
  def gravar_arquivo_antigo(formulario, nome)
    linha = campo(formulario, nome)
    linha.file = arquivo("antigo.png")
    linha.save!(validate: false)
    expect(linha.reload.file).to be_present
    linha.file.identifier
  end

  # Cada porta recebe o nome do campo e devolve o formulario preenchido onde o
  # arquivo cairia.
  shared_examples "porta de entrada" do
    it "caso 4, linha 2: nao grava o arquivo enviado para um campo de texto" do
      enviar("Apelido")

      expect(campo(formulario, "Apelido").file).to be_blank
      expect(resposta_html).to include(mensagem)
    end

    it "caso 4, linha 2: nao grava o arquivo enviado com remove_file no mesmo envio" do
      enviar("Apelido", remove_file: "1")

      expect(campo(formulario, "Apelido").file).to be_blank
      expect(resposta_html).to include(mensagem)
    end

    it "caso 4, linha 2: recusa o envio inteiro, sem gravar nada do que veio junto" do
      antes = CarrierWave::Storage::ActiveRecord::ActiveRecordFile.count

      enviar("Apelido", remove_file: "1", anexo_junto: true)

      expect(CarrierWave::Storage::ActiveRecord::ActiveRecordFile.count).to eq(antes)
      expect(campo(formulario, "Anexo").file).to be_blank
      expect(resposta_html).to include(mensagem)
    end

    it "caso 4, linha 3: recusa o arquivo novo em campo de texto que ja tem arquivo, e o antigo fica" do
      antigo = gravar_arquivo_antigo(formulario, "Apelido")

      enviar("Apelido", nome_do_arquivo: "novo.png")

      expect(campo(formulario, "Apelido").file.identifier).to eq(antigo)
      expect(campo(formulario, "Apelido").file.identifier).not_to eq(identificador_do_novo)
      expect(resposta_html).to include(mensagem)
    end

    it "caso 4, linha 3: o mesmo com remove_file no envio" do
      antigo = gravar_arquivo_antigo(formulario, "Apelido")

      enviar("Apelido", remove_file: "1", nome_do_arquivo: "novo.png")

      expect(campo(formulario, "Apelido").file.identifier).to eq(antigo)
      expect(campo(formulario, "Apelido").file.identifier).not_to eq(identificador_do_novo)
      expect(resposta_html).to include(mensagem)
    end

    it "caso 4, linha 1: grava o mesmo envio num campo de arquivo" do
      enviar("Anexo")

      expect(campo(formulario, "Anexo").file).to be_present
      expect(resposta_html).not_to include(mensagem)
    end
  end

  let(:campos) do
    { "Apelido" => Admissions::FormField::STRING, "Anexo" => Admissions::FormField::FILE }
  end

  def resposta_html
    CGI.unescapeHTML(response.body.to_s)
  end

  describe "inscricao publica" do
    before(:each) do
      template = create_admission_template("Inscricao", campos)
      @processo = FactoryBot.create(
        :admission_process, name: "Mestrado", simple_url: "arq-#{SecureRandom.hex(4)}",
        form_template: template, require_session: false,
        start_date: Date.current - 10.days, end_date: Date.current + 10.days,
        edit_date: Date.current + 20.days
      )
      @inscricao = create_application(@processo, fields: { "Apelido" => "", "Anexo" => "" })
    end

    let(:formulario) { @inscricao.filled_form }

    def enviar(nome, **opcoes)
      put admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token), params: { record: {
        filled_form_attributes: {
          id: formulario.id, enable_submission: "1", fields_attributes: entrada(formulario, nome, **opcoes)
        }
      } }
    end

    include_examples "porta de entrada"

    it "caso 4, linha 6: nao troca a linha que guarda arquivo para um campo de texto (form_field_id)" do
      enviar("Anexo")
      linha = campo(formulario, "Anexo")
      expect(linha.file).to be_present
      texto = @processo.form_template.fields.find_by!(name: "Apelido")

      put admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token), params: { record: {
        filled_form_attributes: { id: formulario.id, enable_submission: "1",
          fields_attributes: { "0" => { id: linha.id, form_field_id: texto.id } } }
      } }

      expect(linha.reload.form_field_id).not_to eq(texto.id)
      expect(resposta_html).to include(mensagem)
    end
  end

  describe "carta de recomendacao" do
    before(:each) do
      template = create_admission_template("Inscricao", { "Nome social" => Admissions::FormField::STRING })
      @carta_template = create_admission_template(
        "Carta", campos, template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
      )
      @processo = FactoryBot.create(
        :admission_process, name: "Mestrado", simple_url: "arqc-#{SecureRandom.hex(4)}",
        form_template: template, letter_template: @carta_template, require_session: false,
        start_date: Date.current - 10.days, end_date: Date.current + 10.days,
        edit_date: Date.current + 20.days
      )
      inscricao = create_application(@processo, fields: { "Nome social" => "x" })
      @pedido = FactoryBot.create(
        :letter_request, admission_application: inscricao, name: "Recomendador",
        filled_form: FactoryBot.create(:filled_form, form_template: @carta_template, is_filled: false)
      )
      @pedido.filled_form.prepare_missing_fields
      @pedido.filled_form.save!
      # Valor "" como o do envio: o envio so com arquivo nao altera a linha.
      @pedido.filled_form.fields.update_all(value: "")
    end

    let(:formulario) { @pedido.filled_form.reload }

    def enviar(nome, **opcoes)
      put admission_letter_path(admission_id: @processo.simple_id, id: @pedido.access_token), params: { record: {
        filled_form_attributes: {
          id: formulario.id, enable_submission: "1", fields_attributes: entrada(formulario, nome, **opcoes)
        }
      } }
    end

    include_examples "porta de entrada"
  end

  describe "formulario de fase do candidato" do
    before(:each) do
      template = create_admission_template("Inscricao", { "Nome social" => Admissions::FormField::STRING })
      @processo = FactoryBot.create(
        :admission_process, name: "Mestrado", simple_url: "arqf-#{SecureRandom.hex(4)}",
        form_template: template, require_session: false,
        start_date: Date.current - 40.days, end_date: Date.current - 10.days,
        edit_date: Date.current - 5.days
      )
      @fase = add_phase(@processo, 1, candidate_form: create_admission_template("Documentos", campos))
      @inscricao = create_application(@processo, admission_phase: @fase, fields: { "Nome social" => "x" })
      @resultado = create_phase_result(
        @inscricao, @fase, Admissions::AdmissionPhaseResult::CANDIDATE,
        filled: false, fields: { "Apelido" => "", "Anexo" => "" }
      )
    end

    let(:formulario) { @resultado.filled_form }

    def enviar(nome, **opcoes)
      put admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token), params: { record: {
        results_attributes: { "0" => {
          id: @resultado.id, admission_phase_id: @fase.id,
          mode: Admissions::AdmissionPhaseResult::CANDIDATE,
          filled_form_attributes: {
            id: formulario.id, enable_submission: "1", fields_attributes: entrada(formulario, nome, **opcoes)
          }
        } }
      } }
    end

    include_examples "porta de entrada"
  end

  describe "tela interna da inscricao" do
    before(:each) do
      sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "arq-admin@ic.uff.br", "Admin")
      template = create_admission_template("Inscricao", campos)
      @processo = create_closed_admission_process(template, simple_url: "arqi-#{SecureRandom.hex(4)}")
      @inscricao = create_application(@processo, fields: { "Apelido" => "", "Anexo" => "" })
    end

    let(:formulario) { @inscricao.filled_form }

    def enviar(nome, **opcoes)
      put admission_application_path(@inscricao), xhr: true, params: {
        can_edit_override: "1",
        record: {
          filled_form_attributes: {
            id: formulario.id, enable_submission: "1", fields_attributes: entrada(formulario, nome, **opcoes)
          }
        }
      }
    end

    include_examples "porta de entrada"
  end

  describe "pre-visualizacao do modelo de formulario" do
    before(:each) do
      sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "arq-prev@ic.uff.br", "Adm")
      @template = create_admission_template("Modelo", campos)
    end

    # A pre-visualizacao nao grava: o arquivo recusado e o que nao chega ao
    # formulario validado, e a pagina diz por que.
    def enviar(nome, remove_file: nil)
      campo = @template.fields.find_by!(name: nome)
      atributos = { form_field_id: campo.id, value: "" }
      atributos[:remove_file] = remove_file if remove_file
      post preview_form_template_path(@template), params: { record: {
        form_template_id: @template.id,
        fields_attributes: { "0" => atributos.merge(file: arquivo) }
      } }
    end

    it "caso 4, linha 2: recusa o arquivo enviado para um campo de texto, sem gravar" do
      enviar("Apelido")

      expect(resposta_html).to include(mensagem)
    end

    it "caso 4, linha 2: recusa tambem com remove_file no mesmo envio" do
      enviar("Apelido", remove_file: "1")

      expect(resposta_html).to include(mensagem)
    end

    it "caso 4, linha 1: aceita o mesmo envio num campo de arquivo" do
      enviar("Anexo")

      expect(response).to have_http_status(:ok)
      expect(resposta_html).not_to include(mensagem)
      expect(resposta_html).to include(I18n.t("active_scaffold.admissions/form_template.preview.valid"))
    end
  end
end
