# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A consulta, os seus parâmetros e o documento emitido deixam no histórico
# quem os criou, alterou ou apagou, como o resto dos cadastros.
RSpec.describe "Histórico de consultas e documentos emitidos", type: :request do
  include_context "consulta somente-leitura na conexao do teste"

  before(:each) do
    @autor = create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.historico@ic.uff.br", "Adm")
    sign_in @autor
  end

  # [evento, autor] de cada versão nova que o bloco deixa para o modelo.
  def versoes_de(modelo)
    ultima = Version.maximum(:id) || 0
    yield
    Version.where("id > ?", ultima).where(item_type: modelo.name).order(:id)
  end

  def resumo(versoes)
    versoes.map { |versao| [versao.event, versao.whodunnit] }
  end

  def do_autor(*eventos)
    eventos.map { |evento| [evento, @autor.id.to_s] }
  end

  describe "a consulta" do
    let(:consulta) { Query.create!(name: "Consulta", sql: "SELECT 1 AS coluna") }

    it "guarda quem criou" do
      versoes = versoes_de(Query) do
        post queries_path, params: { record: { name: "Nova", description: "", sql: "SELECT 1 AS coluna" } }
      end

      expect(resumo(versoes)).to eq(do_autor("create"))
    end

    it "guarda quem alterou e o SQL anterior" do
      consulta
      versoes = versoes_de(Query) do
        patch query_path(consulta), params: { record: { sql: "SELECT 2 AS coluna" } }
      end

      expect(resumo(versoes)).to eq(do_autor("update"))
      expect(versoes.first.reify.sql).to eq("SELECT 1 AS coluna")
    end

    it "guarda quem apagou, e o que ela era com os parâmetros" do
      parametro = QueryParam.create!(query: consulta, name: "valor", value_type: "String", default_value: "padrao")
      dos_parametros = nil
      das_consultas = versoes_de(Query) do
        dos_parametros = versoes_de(QueryParam) { delete query_path(consulta) }
      end

      expect(resumo(das_consultas)).to eq(do_autor("destroy"))
      expect(das_consultas.first.reify.name).to eq("Consulta")
      expect(resumo(dos_parametros)).to eq(do_autor("destroy"))
      expect(dos_parametros.first.item_id).to eq(parametro.id)
    end

    # Controle: ver e executar não são alteração.
    it "não registra a leitura nem a execução" do
      consulta
      versoes = versoes_de(Query) do
        get query_path(consulta)
        get execute_query_path(consulta)
      end

      expect(response).to have_http_status(:ok)
      expect(versoes).to be_empty
    end
  end

  describe "o parâmetro da consulta" do
    before(:each) do
      @consulta = Query.new(name: "Consulta", sql: "SELECT :valor AS coluna")
      @parametro = @consulta.params.build(name: "valor", value_type: "String", default_value: "padrao")
      @consulta.save!
    end

    def linha(**valores)
      { id: @parametro.id, name: "valor", value_type: "String", default_value: "padrao" }.merge(valores)
    end

    it "guarda quem criou" do
      novo = { name: "outro", value_type: "String", default_value: "novo" }
      versoes = versoes_de(QueryParam) do
        patch query_path(@consulta), params: { record: { params: { @parametro.id.to_s => linha, "1700000000" => novo } } }
      end

      expect(resumo(versoes)).to eq(do_autor("create"))
    end

    it "guarda quem alterou e o valor anterior" do
      versoes = versoes_de(QueryParam) do
        patch query_path(@consulta),
          params: { record: { params: { @parametro.id.to_s => linha(default_value: "trocado") } } }
      end

      expect(resumo(versoes)).to eq(do_autor("update"))
      expect(versoes.first.reify.default_value).to eq("padrao")
    end

    it "guarda quem apagou" do
      versoes = versoes_de(QueryParam) { delete query_param_path(@parametro) }

      expect(resumo(versoes)).to eq(do_autor("destroy"))
    end
  end

  describe "o documento emitido" do
    def documento(**valores)
      arquivo = CarrierWave::Storage::ActiveRecord::ActiveRecordFile.create!(
        original_filename: "documento.pdf", content_type: "application/pdf",
        binary: "conteudo", medium_hash: SecureRandom.hex(16)
      )
      FactoryBot.create(:report, user: @autor, carrierwave_file: arquivo, **valores)
    end

    it "guarda quem emitiu um PDF assinado por QR Code" do
      consulta = Query.create!(name: "Consulta", sql: "SELECT 'Texto' AS coluna")
      declaracao = Assertion.create!(
        name: "Declaração", query: consulta, template_type: "Liquid", assertion_template: "{{ coluna }}"
      )
      versoes = versoes_de(Report) do
        get override_signature_assertion_pdf_assertion_path(declaracao, format: :pdf, signature_type: "qr_code")
      end

      expect(response.media_type).to eq("application/pdf")
      expect(resumo(versoes)).to eq(do_autor("create"))
      expect(Report.last.carrierwave_file).to be_present
    end

    it "guarda quem mudou o prazo e o prazo anterior" do
      emitido = documento(expires_at: Date.new(2099, 1, 1))
      versoes = versoes_de(Report) do
        patch report_path(emitido), params: { record: { expires_at: "31/12/2099" } }
      end

      expect(emitido.reload.expires_at).to eq(Date.new(2099, 12, 31))
      expect(resumo(versoes)).to eq(do_autor("update"))
      expect(versoes.first.reify.expires_at).to eq(Date.new(2099, 1, 1))
    end

    it "guarda quem invalidou" do
      emitido = documento
      versoes = versoes_de(Report) { put invalidate_report_path(emitido) }

      expect(emitido.reload).to have_attributes(invalidated_by: @autor, carrierwave_file_id: nil)
      expect(resumo(versoes)).to eq(do_autor("update"))
    end
  end

  # O documento emitido não se apaga, então a lista não oferece a dos removidos.
  it "não acrescenta à tela de documentos a lista de registros removidos" do
    get reports_path

    expect(response).to have_http_status(:ok)
    expect(Nokogiri::HTML(response.body).css("a[href*='#{deleted_reports_path}']")).to be_empty
  end

  # O tipo de cada um tem nome na tela, que liga a versão ao registro.
  it "aparece na tela de versões" do
    consulta = Query.new(name: "Consulta do histórico", sql: "SELECT :valor AS coluna")
    consulta.params.build(name: "valor", value_type: "String", default_value: "padrao")
    consulta.save!
    emitido = FactoryBot.create(:report, user: @autor)

    get versions_path

    expect(response).to have_http_status(:ok)
    linhas = Nokogiri::HTML(response.body).css("tr.record")
    { query_path(consulta) => "Consulta", query_param_path(consulta.params.first) => "Parâmetro",
      report_path(emitido) => "Documento" }.each do |caminho, tipo|
      linha = linhas.find { |l| l.css("td.current_object-column a[href='#{caminho}']").any? }
      expect(linha&.css("td.item_type-column")&.text&.squish).to start_with(tipo)
    end
  end
end
