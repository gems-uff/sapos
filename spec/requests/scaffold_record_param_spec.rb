# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O envio da edição e da criação sem o conjunto `record`, ou com outra coisa no
# lugar dele, responde 400 em todo scaffold, sem gravar
# (config/initializers/active_scaffold_record_param.rb). O outro lado também é
# cobrado: o formulário que as telas oferecem manda o conjunto, mesmo enviado
# sem preencher nada, e quem grava sem ler o `record` não é recusado. A exceção
# é o formulário da condição, que com o modo "Nenhuma" manda o `record` em
# branco e recebe o 400
# (spec/requests/scaffold_update_without_record_spec.rb).
RSpec.describe "Conjunto record dos formularios de scaffold", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include AbilityDataset
  include RouteProbe
  include HttpMatrix

  before(:each) do
    travel_to GoldenMaster::FROZEN_AT
    build_ability_dataset
  end
  after(:each) { travel_back }

  def rotas(*acoes)
    RouteProbe.routes.select do |rota|
      acoes.include?(rota.action) && RouteProbe.model_for(rota.controller) &&
        (rota.journey.required_parts - [:id]).empty?
    end
  end

  # O desfecho do envio, e em @gravou se o banco mudou; o savepoint o desfaz.
  # Entra de novo a cada pedido: a exceção de um pedido derruba a sessão do
  # teste, e o seguinte sairia como 401 do Devise.
  def pedir(rota, alvo, params = {}, xhr: false)
    antes = rastro(rota, alvo)
    desfecho = nil
    ActiveRecord::Base.transaction(requires_new: true) do
      sign_in @usuario
      desfecho = probe_outcome(rota) do
        process rota.verb.downcase.to_sym, route_path(rota, id: alvo&.id || 0),
          params: params, xhr: xhr, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
      end
      @gravou = rastro(rota, alvo) != antes
      raise ActiveRecord::Rollback
    end
    desfecho
  end

  describe "ausente ou de outro tipo" do
    # A edição da candidatura trata a falta por conta própria e volta com o
    # motivo (spec/requests/admissions/admission_application_edit_closed_spec.rb).
    RESPOSTA_PROPRIA = { "admissions/admission_applications#update" => "200" }.freeze
    # Defeito à parte, que não é da falta do conjunto: a criação do documento lê
    # a extensão do nome do arquivo sem conferir se ele veio
    # (ReportsController#before_create_save), e o controle não o manda.
    CONTROLE_COM_ERRO = { "reports#create" => "erro TypeError" }.freeze
    NAO_ATENDE = ["negado", "negado (active_scaffold)", "ação desabilitada"].freeze

    # O que o conjunto de dados não tem, e sem o que a edição não teria alvo: a
    # variável e o formulário de consolidação, que é do mesmo modelo dos outros
    # formulários, mas só ele abre na tela de consolidação.
    before(:each) do
      FactoryBot.create(:custom_variable, variable: CustomVariable::VARIABLES.keys.first)
      @consolidacao = FactoryBot.create(:form_template, template_type: Admissions::FormTemplate::CONSOLIDATION_FORM)
      @usuario = vestir_perfil(perfil("administrador"))
    end

    def alvo_da(rota)
      return alvos(rota).keys.first unless por_registro?(rota) && rota.controller == "admissions/consolidation_templates"

      @consolidacao
    end

    it "e recusado com 400 em todo scaffold que grava, e nada muda" do
      errados = []
      conferidas = Hash.new(0)

      rotas("update", "create").each do |rota|
        alvo = alvo_da(rota)
        # Controle: o mesmo envio com o conjunto, ainda que sem campo da tela,
        # não recebe o 400 nem termina em erro interno. Fica de fora a rota que
        # o scaffold não oferece.
        controle = pedir(rota, alvo, { record: { fora_do_formulario: "1" } })
        next if NAO_ATENDE.include?(controle)

        acao = "#{rota.controller}##{rota.action}"
        ruim = controle.match?(/\A(400|5\d\d|não encontrado|erro )/)
        ruim = controle != CONTROLE_COM_ERRO[acao] if CONTROLE_COM_ERRO.key?(acao)
        errados << "#{rota} com record: #{controle}" if ruim
        conferidas[rota.action] += 1
        esperado = RESPOSTA_PROPRIA.fetch(acao, "400")
        [{}, { record: "abc" }, { record: ["x"] }].product([false, true]).each do |params, xhr|
          desfecho = pedir(rota, alvo, params, xhr: xhr)
          errados << "#{rota} #{params} xhr=#{xhr}: #{desfecho}" unless desfecho == esperado
          errados << "#{rota} #{params} xhr=#{xhr}: gravou" if @gravou
        end
      end

      expect(conferidas["update"]).to be > 140
      expect(conferidas["create"]).to be > 70
      expect(errados).to be_empty, errados.join("\n")
    end
  end

  describe "enviado pela tela" do
    # Os campos da condição, na criação e na edição, são montados por JavaScript
    # (form_condition_widget.js); o HTML traz só o campo que ele substitui, de
    # nome `record`. Nos modos "Condição", "E" e "Ou" eles levam os nomes do
    # conjunto; no modo "Nenhuma" vai só o `record` em branco, e a resposta é o
    # 400.
    MONTADO_POR_JAVASCRIPT = ["admissions/form_conditions#new", "admissions/form_conditions#edit"].freeze

    # Os campos que o navegador manda sempre: fora o desabilitado, o que só vai
    # marcado e o que só vai com arquivo escolhido.
    def sempre_enviados(formulario)
      campos = formulario.css("input[name^='record['], select[name^='record['], textarea[name^='record[']")
      campos.reject do |campo|
        campo["disabled"] || campo["multiple"] || %w[checkbox radio file submit].include?(campo["type"]) ||
          campo.ancestors("fieldset[disabled]").any?
      end
    end

    # O professor e a secretaria recebem formulários com campo só para leitura.
    ["administrador", "secretaria", "professor (nota em todo semestre)"].each do |rotulo|
      it "vai em todo formulario, ate sem preencher nada: #{rotulo}" do
        @usuario = vestir_perfil(perfil(rotulo))
        conferidos = 0
        sem_conjunto = []

        rotas("new", "edit").each do |rota|
          alvos(rota).each do |alvo, nome|
            next unless pedir(rota, alvo) == "200"

            Nokogiri::HTML(response.body).css("form.as_form.create, form.as_form.update").each do |formulario|
              conferidos += 1
              sem_conjunto << [rota, nome] if sempre_enviados(formulario).empty?
            end
          end
        end

        expect(conferidos).to be > (rotulo.start_with?("professor") ? 10 : 100)
        faltam = sem_conjunto.reject { |rota, _| MONTADO_POR_JAVASCRIPT.include?("#{rota.controller}##{rota.action}") }
        expect(faltam.map { |rota, nome| "#{rota} #{nome}" }).to eq([])
      end
    end
  end

  # A gem deixa o controller gravar sem o record da requisição: com os campos
  # vindos de outro lugar (attributes), ou com o registro já preparado
  # (no_record_param_update).
  describe "que o controller dispensa" do
    before(:each) do
      @usuario = vestir_perfil(perfil("administrador"))
      @pais = FactoryBot.create(:country, name: "Nome Antigo")
      sign_in @usuario
    end

    def controlador(metodo, &)
      allow_any_instance_of(CountriesController).to receive(metodo, &)
    end

    it "nao e cobrado de quem grava o registro ja preparado" do
      controlador(:do_update) do |tela|
        tela.send(:do_edit)
        tela.instance_variable_get(:@record).name = "Nome Novo"
        tela.send(:update_save, no_record_param_update: true)
      end
      patch "/countries/#{@pais.id}"

      expect(response).to have_http_status(:found)
      expect(@pais.reload.name).to eq("Nome Novo")
    end

    it "nao e cobrado da criacao que recebe os campos de outro lugar" do
      controlador(:do_create) do |tela|
        # O dublê toma o lugar do do_create, que aqui se chama pelo módulo.
        ActiveScaffold::Actions::Create.instance_method(:do_create)
          .bind_call(tela, attributes: { name: "Pais Novo" }.with_indifferent_access)
      end
      post "/countries"

      expect(response).to have_http_status(:found)
      expect(Country.where(name: "Pais Novo")).to exist
    end

    it "nao e cobrado da edicao que recebe os campos de outro lugar" do
      controlador(:do_update) do |tela|
        tela.send(:do_edit)
        tela.send(:update_save, attributes: { name: "Nome Novo" }.with_indifferent_access)
      end
      patch "/countries/#{@pais.id}"

      expect(response).to have_http_status(:found)
      expect(@pais.reload.name).to eq("Nome Novo")
    end
  end
end
