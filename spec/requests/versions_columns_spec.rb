# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Lista e detalhe de versoes (#720). A lista so via versoes de objeto vivo com
# rota propria; o objeto apagado, o modelo sem `<item_type>_path` (todo modelo
# de admissions cai no rescue) e o detalhe com a versao anterior nunca rodavam.
RSpec.describe "Versoes: lista e detalhe", type: :request do
  before(:each) do
    sign_in create_confirmed_user(
      [FactoryBot.create(:role_administrador)], "adm_versoes_colunas@ic.uff.br", "Adm"
    )
  end

  def linha_da_lista(version)
    Nokogiri::HTML(response.body).css("tr[id$='-#{version.id}-row']").first
  end

  def objeto_atual(version)
    linha_da_lista(version).css("td.current_object-column").text.squish
  end

  it "a lista marca o objeto apagado" do
    pais = FactoryBot.create(:country, name: "Pais Apagado")
    pais.destroy!
    versao = Version.where(item_type: "Country", item_id: pais.id, event: "destroy").last

    get versions_path

    expect(response).to have_http_status(:ok)
    expect(objeto_atual(versao)).to eq("Objeto Deletado")
  end

  it "a lista troca o link por texto quando o modelo nao tem rota" do
    maquina = FactoryBot.create(:ranking_machine, name: "Maquina Versionada")
    versao = Version.where(item_type: "Admissions::RankingMachine", item_id: maquina.id).last

    get versions_path

    expect(response).to have_http_status(:ok)
    expect(objeto_atual(versao)).to eq("Objeto de Relacionamento")
  end

  # Controle: objeto vivo com rota vira link para ele.
  it "a lista liga o objeto vivo com rota" do
    pais = FactoryBot.create(:country, name: "Pais Vivo")
    versao = Version.where(item_type: "Country", item_id: pais.id).last

    get versions_path

    link = linha_da_lista(versao).css("td.current_object-column a").first
    expect(link.text).to eq("Pais Vivo")
    expect(link["href"]).to eq(country_path(pais))
  end

  # A versao guarda o objeto antes da mudanca, em YAML; o detalhe mostra cada
  # coluna dele, menos as que VersionsHelper enumera e as em branco.
  describe "detalhe" do
    def objeto_mostrado(versao)
      get version_path(versao)

      expect(response).to have_http_status(:ok)
      Nokogiri::HTML(response.body).css("dd.old_version-view").first.text.strip
    end

    def ultima_versao(objeto, event = "update")
      Version.where(item_type: objeto.class.polymorphic_name, item_id: objeto.id, event: event).order(:id).last
    end

    it "lista as propriedades do objeto anterior, com o conteudo escapado" do
      pais = FactoryBot.create(:country, name: "Pais <b>Antigo</b><br>")
      pais.update!(name: "Pais Novo")

      linhas = objeto_mostrado(ultima_versao(pais)).lines.map(&:strip)

      expect(linhas).to include("name: Pais <b>Antigo</b><br>", "id: #{pais.id}")
      expect(linhas.join).not_to include("created_at", "updated_at")
      expect(linhas).not_to include("---")
    end

    it "fica vazio na versao de criacao" do
      pais = FactoryBot.create(:country, name: "Pais Criado")

      expect(objeto_mostrado(ultima_versao(pais, "create"))).to eq("")
    end

    it "mostra o prazo anterior do documento emitido" do
      documento = FactoryBot.create(:report, expires_at: Date.new(2099, 1, 1))
      documento.update!(expires_at: Date.new(2099, 12, 31))

      expect(objeto_mostrado(ultima_versao(documento)).lines.map(&:strip)).to include("expires_at: 2099-01-01")
    end

    it "mostra inteiro o SQL anterior da consulta" do
      sql = <<~SQL.strip
        SELECT name AS nome, updated_at AS password_sign_in
        FROM countries

          WHERE created_at IS NOT NULL AND 2024 = :ano_semestre_atual
        ORDER BY name
      SQL
      consulta = Query.new(name: "Consulta", sql: sql)
      consulta.params.build(name: "ano_semestre_atual", value_type: "Integer", default_value: "2024")
      consulta.save!
      consulta.update!(sql: "SELECT :ano_semestre_atual AS ano")

      expect(objeto_mostrado(ultima_versao(consulta))).to include("sql: #{sql}")
    end

    it "do usuario, mostra as datas da conta e esconde o que da acesso a ela" do
      escondidas = %w[
        encrypted_password reset_password_token confirmation_token unlock_token invitation_token
      ]
      usuario = create_confirmed_user([], "conta_versionada@ic.uff.br", "Conta Versionada")
      usuario.update_columns(
        **escondidas.index_with { |coluna| "valor-de-#{coluna}" },
        locked_at: Time.zone.local(2024, 5, 6, 12), remember_created_at: Time.zone.local(2024, 5, 7, 12),
        sign_in_count: 7, current_sign_in_at: Time.zone.local(2024, 5, 8, 12), last_sign_in_at: Time.zone.local(2024, 5, 9, 12),
        current_sign_in_ip: "192.0.2.1", last_sign_in_ip: "192.0.2.2"
      )
      usuario.reload.update!(name: "Conta Renomeada")
      versao = ultima_versao(usuario)
      expect(versao.object).to include(*escondidas.map { |coluna| "valor-de-#{coluna}" })

      mostrado = objeto_mostrado(versao)
      colunas = mostrado.lines.map { |linha| linha.strip.split(":").first }
      expect(colunas).to include("name", "email", "confirmed_at", "locked_at")
      expect(mostrado).not_to include("valor-de-")
      expect(colunas & (escondidas + %w[
        created_at updated_at sign_in_count current_sign_in_at last_sign_in_at current_sign_in_ip
        last_sign_in_ip remember_created_at
      ])).to be_empty
    end

    it "esconde o codigo da candidatura e o da carta" do
      candidatura = FactoryBot.create(:admission_application)
      carta = FactoryBot.create(:letter_request, admission_application: candidatura)
      candidatura.update_columns(token: "valor-da-candidatura")
      carta.update_columns(access_token: "valor-da-carta")
      candidatura.reload.update!(name: "Nome Novo")
      carta.reload.update!(name: "Indicado Novo")

      [candidatura, carta].each do |objeto|
        mostrado = objeto_mostrado(ultima_versao(objeto))
        expect(mostrado).to include("name: ")
        expect(mostrado).not_to include("valor-da")
      end
    end

    # As colunas que users teve antes do Devise: a versao antiga ainda as guarda.
    %w[hashed_password salt].each do |coluna|
      it "esconde #{coluna} da versao antiga de usuario" do
        versao = Version.create!(item_type: "User", item_id: 1, event: "update",
          object: "---\nid: 1\nname: Conta Antiga\n#{coluna}: valor-antigo\n")
        expect(objeto_mostrado(versao).lines.map(&:strip)).to eq(["id: 1", "name: Conta Antiga"])
      end
    end

    it "esconde o resumo do link de troca de e-mail da candidatura" do
      candidatura = FactoryBot.create(:admission_application)
      candidatura.update_columns(email_change_digest: "valor-do-resumo", pending_email: "novo@example.com")
      candidatura.reload.update!(name: "Nome Novo")
      versao = ultima_versao(candidatura)
      expect(versao.object).to include("valor-do-resumo")

      mostrado = objeto_mostrado(versao)
      expect(mostrado).to include("pending_email: novo@example.com")
      expect(mostrado).not_to include("email_change_digest", "valor-do-resumo")
    end

    # O que versoes antigas podem trazer: outro formato do mesmo YAML, objeto
    # de classe que nao existe mais, ou texto que nao e YAML.
    describe "com o objeto gravado em outro formato" do
      def mostrado(objeto)
        versao = Version.create!(item_type: "Country", item_id: 1, event: "update", object: objeto)
        objeto_mostrado(versao)
      end

      it "omite as colunas em branco e resolve a data repetida" do
        yaml = "---\nid: 1\nname: \nnationality:\nnote: ''\nstart_date: &1 2020-01-02\nend_date: *1\nactive: false\n"
        expect(mostrado(yaml).lines.map(&:strip)).to eq(
          ["id: 1", "start_date: 2020-01-02", "end_date: 2020-01-02", "active: false"]
        )
      end

      it "mostra a coluna que guarda um objeto, sem carrega-lo" do
        yaml = "---\nname: Brasil\nstart_date: !ruby/object:ClasseQueSaiu\n  utc: 2020-01-02\n  zone: UTC\n" \
          "updated_at: !ruby/object:ClasseQueSaiu\n  utc: 2021-01-02\nnationality: brasileiro\n"
        texto = mostrado(yaml)
        expect(texto).to include("name: Brasil", "2020-01-02", "nationality: brasileiro")
        expect(texto).not_to include("2021-01-02")
      end

      it "esconde a coluna gravada como simbolo ou entre aspas" do
        yaml = "---\n:encrypted_password: segredo\n\"unlock_token\": segredo\nname: Brasil\n"
        expect(mostrado(yaml)).to eq("name: Brasil")
      end

      ["name: \"sem fim\nencrypted_password: segredo\n", "encrypted_password segredo", "- segredo\n"].each do |texto|
        it "avisa que nao leu, sem mostrar o texto (#{texto.inspect})" do
          expect(mostrado(texto)).to eq(I18n.t("activerecord.attributes.version.old_version_unreadable"))
        end
      end
    end
  end
end
