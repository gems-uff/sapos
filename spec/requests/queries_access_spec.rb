# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A consulta e os seus parâmetros são escritos só pelo administrador. A
# coordenação e a secretaria os veem e executam, e usam a consulta pronta nas
# telas que dependem dela; o professor e o aluno não a acessam.
#
# A recusa se julga pelo banco e pela exceção do cancancan, que fora de IP
# local sobe inteira (ver RouteProbe::REMOTE_ADDR).
RSpec.describe "Acesso às consultas", type: :request do
  include_context "consulta somente-leitura na conexao do teste"

  PAPEIS_DE_CONSULTA = {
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

  def desfecho(verbo, caminho, **opcoes)
    process(verbo, caminho, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }, **opcoes)
    :passou
  rescue CanCan::AccessDenied
    :negado
  end

  def pedir(pedido, **opcoes)
    verbo, caminho, params = instance_exec(&pedido)
    desfecho(verbo, caminho, params: params || {}, **opcoes)
  end

  def gravadas
    [Query, QueryParam].map { |modelo| modelo.order(:id).map(&:attributes) }
  end

  before(:each) do
    @query = Query.new(name: "Consulta oficial", description: "Descrição oficial", sql: "SELECT :valor AS coluna")
    @param = @query.params.build(name: "valor", value_type: "String", default_value: "padrao")
    @query.save!
  end

  leituras = {
    "lista as consultas" => -> { [:get, queries_path] },
    "abre a busca de consultas" => -> { [:get, show_search_queries_path] },
    "vê a consulta" => -> { [:get, query_path(@query)] },
    "executa a consulta" => -> { [:get, execute_query_path(@query), { query_params: { valor: "informado" } }] },
    "lista os parâmetros" => -> { [:get, query_params_path] },
    "abre a busca de parâmetros" => -> { [:get, show_search_query_params_path] },
    "vê o parâmetro" => -> { [:get, query_param_path(@param)] },
  }

  formularios = {
    "abre o formulário de nova consulta" => -> { [:get, new_query_path] },
    "abre o formulário de edição da consulta" => -> { [:get, edit_query_path(@query)] },
    "abre o formulário de novo parâmetro" => -> { [:get, new_query_param_path] },
    "abre o formulário de edição do parâmetro" => -> { [:get, edit_query_param_path(@param)] },
  }

  consulta = { name: "Consulta trocada", description: "", sql: "SELECT 2 AS outra" }
  escritas = {
    "cria consulta" => -> { [:post, queries_path, { record: consulta }] },
    "altera a consulta por PATCH" => -> { [:patch, query_path(@query), { record: { sql: "SELECT :valor AS outra" } }] },
    "altera a consulta por PUT" => -> { [:put, query_path(@query), { record: { sql: "SELECT :valor AS outra" } }] },
    "altera o parâmetro pelo formulário da consulta" => lambda do
      linha = { id: @param.id, name: "valor", value_type: "String", default_value: "trocado" }
      [:patch, query_path(@query), { record: { params: { @param.id.to_s => linha } } }]
    end,
    "cria parâmetro pelo formulário da consulta" => lambda do
      mantido = { id: @param.id, name: "valor", value_type: "String", default_value: "padrao" }
      novo = { name: "outro", value_type: "String", default_value: "novo" }
      [:patch, query_path(@query), { record: { params: { @param.id.to_s => mantido, "1700000000" => novo } } }]
    end,
    "apaga a consulta" => -> { [:delete, query_path(@query)] },
    "altera o parâmetro por PATCH" => -> { [:patch, query_param_path(@param), { record: { default_value: "trocado" } }] },
    "altera o parâmetro por PUT" => -> { [:put, query_param_path(@param), { record: { default_value: "trocado" } }] },
    "apaga o parâmetro" => -> { [:delete, query_param_path(@param)] },
  }

  # Rotas de escrita que o scaffold declara e nenhuma tela usa: não gravam por
  # papel nenhum, e quem não escreve consulta nem passa da autorização.
  sem_tela = {
    "duplica a consulta" => -> { [:post, duplicate_query_path(@query)] },
    "altera a consulta na lista" => -> { [:post, update_column_query_path(@query), { column: "name", value: "Outra" }] },
    "associa consulta existente" => -> { [:post, add_existing_queries_path] },
    "duplica o parâmetro" => -> { [:post, duplicate_query_param_path(@param)] },
    "altera o parâmetro na lista" => lambda do
      [:post, update_column_query_param_path(@param), { column: "default_value", value: "trocado" }]
    end,
    "associa parâmetro existente" => -> { [:post, add_existing_query_params_path] },
    "cria parâmetro avulso" => -> { [:post, query_params_path, { record: { name: "novo", value_type: "String" } }] },
  }

  PAPEIS_DE_CONSULTA.slice("administrador", "coordenação", "secretaria").each do |nome, papel|
    context "#{nome}, para ver e executar" do
      before(:each) { entrar(papel) }

      leituras.each do |acao, pedido|
        it acao do
          expect(pedir(pedido)).to eq(:passou)
          expect(response).to have_http_status(:ok)
        end
      end

      it "vê o SQL, o parâmetro e o resultado da execução" do
        get query_path(@query)
        expect(response.body).to include("SELECT :valor AS coluna", "valor")

        get execute_query_path(@query), params: { query_params: { valor: "informado" } }
        celulas = Nokogiri::HTML(response.body).css("table.query-results tbody td").map(&:text)
        expect(celulas).to eq(["informado"])
      end

      it "tem o item no menu" do
        get reports_path

        expect(Nokogiri::HTML(response.body).css("a[href='#{queries_path}']")).not_to be_empty
      end
    end
  end

  PAPEIS_DE_CONSULTA.slice("coordenação", "secretaria").each do |nome, papel|
    context "#{nome}, para escrever" do
      before(:each) { entrar(papel) }

      formularios.each do |acao, pedido|
        it "não #{acao}" do
          expect(pedir(pedido)).to eq(:negado)
        end
      end

      escritas.each do |acao, pedido|
        [false, true].each do |xhr|
          it "não #{acao}#{" pelo formulário da tela (AJAX)" if xhr}" do
            resultado = nil

            expect { resultado = pedir(pedido, xhr: xhr) }.not_to change { gravadas }
            expect(resultado).to eq(:negado)
          end
        end
      end

      sem_tela.each do |acao, pedido|
        it "não #{acao}" do
          resultado = nil

          expect { resultado = pedir(pedido) }.not_to change { gravadas }
          expect(resultado).to eq(:negado)
        end
      end

      it "não recebe na lista os links de criar, editar e excluir" do
        get queries_path

        expect(links_da_lista).to eq(novo: false, editar: false, excluir: false, executar: true)
      end
    end
  end

  def links_da_lista
    pagina = Nokogiri::HTML(response.body)
    {
      novo: pagina.css("a[href*='#{new_query_path}']").any?,
      editar: pagina.css("#as_queries-edit-#{@query.id}-link[href]").any?,
      excluir: pagina.css("#as_queries-destroy-#{@query.id}-link[href]").any?,
      executar: pagina.css("#as_queries-execute-#{@query.id}-link[href]").any?,
    }
  end

  # Controle: os mesmos pedidos, pelo administrador, abrem e gravam.
  context "administrador, para escrever" do
    before(:each) { entrar(:role_administrador) }

    formularios.each do |acao, pedido|
      it acao do
        expect(pedir(pedido)).to eq(:passou)
        expect(response).to have_http_status(:ok)
      end
    end

    escritas.each do |acao, pedido|
      it acao do
        resultado = nil

        expect { resultado = pedir(pedido) }.to change { gravadas }
        expect(resultado).to eq(:passou)
      end
    end

    it "recebe na lista os links de criar, editar, excluir e executar" do
      get queries_path

      expect(links_da_lista).to eq(novo: true, editar: true, excluir: true, executar: true)
    end
  end

  PAPEIS_DE_CONSULTA.slice("professor", "aluno").each do |nome, papel|
    context nome do
      before(:each) { entrar(papel) }

      leituras.merge(formularios).each do |acao, pedido|
        it "não #{acao}" do
          expect(pedir(pedido)).to eq(:negado)
        end
      end

      escritas.merge(sem_tela).each do |acao, pedido|
        it "não #{acao}" do
          resultado = nil

          expect { resultado = pedir(pedido) }.not_to change { gravadas }
          expect(resultado).to eq(:negado)
        end
      end
    end
  end

  # A coordenação continua dona da notificação e da declaração: escolhe nelas
  # uma consulta que existe, e não a altera por ali.
  describe "a consulta nas telas da coordenação" do
    before(:each) do
      entrar(:role_coordenacao)
      @outra = Query.create!(name: "Outra consulta", sql: "SELECT 'destino@ic.uff.br' AS email")
      @notificacao = FactoryBot.create(
        :notification, query: @outra, title: "Aviso", frequency: Notification::MANUAL,
        to_template: "{{ email }}", subject_template: "Assunto", body_template: "Corpo", individual: true
      )
      @declaracao = Assertion.create!(
        name: "Declaração", query: @outra, template_type: "Liquid", assertion_template: "Texto"
      )
    end

    def notificacao_nova
      {
        title: "Nova notificação", frequency: Notification::MANUAL, notification_offset: "0", query_offset: "0",
        query: @query.id, individual: "1", to_template: "a@ic.uff.br", subject_template: "S", body_template: "C"
      }
    end

    it "cria notificação com consulta existente" do
      post notifications_path, params: { record: notificacao_nova }

      expect(Notification.find_by(title: "Nova notificação")&.query).to eq(@query)
    end

    it "troca a consulta da notificação por outra existente" do
      patch notification_path(@notificacao), params: { record: { query: @query.id } }

      expect(@notificacao.reload.query).to eq(@query)
    end

    it "cria e altera declaração com consulta existente" do
      post assertions_path, params: { record: { name: "Nova declaração", query: @query.id, assertion_template: "T" } }
      expect(Assertion.find_by(name: "Nova declaração")&.query).to eq(@query)

      patch assertion_path(@declaracao), params: { record: { query: @query.id } }
      expect(@declaracao.reload.query).to eq(@query)
    end

    it "encontra no formulário da notificação as consultas para escolher" do
      get edit_notification_path(@notificacao)

      opcoes = Nokogiri::HTML(response.body).css("select[name='record[query]'] option").map { |o| o["value"] }
      expect(opcoes).to include(@query.id.to_s, @outra.id.to_s)
    end

    it "vê o SQL da consulta que escolhe no formulário da notificação" do
      post render_field_notifications_path,
        params: { column: "query", value: @query.id, record: { query: @query.id } }, xhr: true

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("SELECT :valor AS coluna")
    end

    it "simula e envia a notificação" do
      get simulate_notification_path(@notificacao)
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("destino@ic.uff.br")

      expect(desfecho(:post, execute_now_notification_path(@notificacao), xhr: true)).to eq(:passou)
      expect(response).to have_http_status(:ok)
    end

    it "simula a declaração" do
      get simulate_assertion_path(@declaracao)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Texto")
    end

    {
      "notificação" => -> { notification_path(@notificacao) },
      "declaração" => -> { assertion_path(@declaracao) },
    }.each do |tela, caminho|
      it "não altera nem cria consulta pela #{tela}" do
        alterada = { id: @outra.id, name: "Trocada", sql: "SELECT 3 AS outra" }
        nova = { name: "Nova", sql: "SELECT 3 AS outra" }

        [alterada, nova].each do |valores|
          expect { desfecho(:patch, instance_exec(&caminho), params: { record: { query: valores } }) }
            .not_to change { gravadas }
        end
      end
    end
  end
end
