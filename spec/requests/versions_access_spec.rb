# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O histórico de versões reúne todos os cadastros, e só o administrador lê
# todos eles: a tela é só dele.
#
# A recusa se julga pela exceção do cancancan, que fora de IP local sobe
# inteira (ver RouteProbe::REMOTE_ADDR).
RSpec.describe "Acesso ao histórico de versões", type: :request do
  PAPEIS_DE_VERSAO = {
    "administrador" => :role_administrador, "coordenação" => :role_coordenacao,
    "secretaria" => :role_secretaria, "professor" => :role_professor, "aluno" => :role_aluno,
  }.freeze

  def entrar(papel)
    vinculo = {
      role_professor: -> { { professor: FactoryBot.create(:professor) } },
      role_aluno: -> { { student: FactoryBot.create(:student) } },
    }.fetch(papel, -> { {} }).call
    sign_in create_confirmed_user([FactoryBot.create(papel)], "#{papel}@ic.uff.br", "Usuario", **vinculo)
  end

  def desfecho(pedido)
    verbo, caminho, params = instance_exec(&pedido)
    process(verbo, caminho, params: params || {}, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR })
    :passou
  rescue CanCan::AccessDenied
    :negado
  end

  before(:each) do
    pais = FactoryBot.create(:country, name: "País anterior")
    pais.update!(name: "País novo")
    @versao = Version.where(item_type: "Country", item_id: pais.id, event: "update").last
  end

  leituras = {
    "lista" => -> { [:get, versions_path] },
    "ordena a lista" => -> { [:get, versions_path, { sort: "created_at", sort_direction: "ASC" }] },
    "abre a busca" => -> { [:get, show_search_versions_path] },
    "busca" => -> { [:get, versions_path, { search: "Country" }] },
    "abre a lista de um registro" => -> { [:get, "/versions/#{@versao.id}/list"] },
    "vê o detalhe" => -> { [:get, version_path(@versao)] },
  }

  escritas = {
    "cria" => -> { [:post, versions_path, { record: { event: "update" } }] },
    "altera" => -> { [:patch, version_path(@versao), { record: { event: "create" } }] },
    "apaga" => -> { [:delete, version_path(@versao)] },
  }

  # Os endereços dos links da página, menu incluído.
  def itens_do_menu(caminho)
    get caminho
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body).css("a").map { |a| a["href"] }
  end

  context "administrador" do
    before(:each) { entrar(:role_administrador) }

    leituras.each do |acao, pedido|
      it acao do
        expect(desfecho(pedido)).to eq(:passou)
        expect(response).to have_http_status(:ok)
      end
    end

    it "vê no detalhe o que o registro era" do
      get version_path(@versao)

      expect(response.body).to include("País anterior")
    end

    it "tem o item no menu" do
      expect(itens_do_menu(users_path)).to include(versions_path)
    end
  end

  PAPEIS_DE_VERSAO.except("administrador").each do |nome, papel|
    context nome do
      before(:each) { entrar(papel) }

      leituras.each do |acao, pedido|
        it "não #{acao}" do
          expect(desfecho(pedido)).to eq(:negado)
        end
      end
    end
  end

  # Controle: o histórico não se escreve por papel nenhum.
  PAPEIS_DE_VERSAO.each do |nome, papel|
    escritas.each do |acao, pedido|
      it "#{nome} não #{acao} versão" do
        entrar(papel)
        gravadas = -> { Version.where(item_type: "Country").order(:id).map(&:attributes) }
        resultado = nil

        expect { resultado = desfecho(pedido) }.not_to change { gravadas.call }
        expect(resultado).to eq(:negado)
      end
    end
  end

  it "a coordenação não tem o item no menu, e tem os outros da configuração" do
    entrar(:role_coordenacao)

    itens = itens_do_menu(users_path)
    expect(itens).not_to include(versions_path)
    expect(itens).to include(roles_path, email_templates_path)
  end

  it "a secretaria não tem a aba de configuração no menu, e tem as outras" do
    entrar(:role_secretaria)

    itens = itens_do_menu(students_path)
    expect(itens).not_to include(versions_path)
    expect(itens).to include(students_path)
  end
end
