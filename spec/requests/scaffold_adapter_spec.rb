# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O link que abre dentro da lista ou numa janela diz ao servidor em que
# envoltório a resposta vem. Só valem os dois que o JavaScript do active_scaffold
# manda; o resto é ignorado, e a resposta é a do pedido sem envoltório
# (config/initializers/active_scaffold_adapter.rb).
RSpec.describe "Envoltorio da resposta dos scaffolds", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include AbilityDataset
  include RouteProbe

  before(:each) do
    travel_to GoldenMaster::FROZEN_AT
    build_ability_dataset
  end
  after(:each) { travel_back }

  FORA_DA_LISTA = {
    "outro nome" => "_messages",
    "nome desconhecido" => "_nenhuma",
    "nome vazio" => "",
    "nome aninhado" => { "partial" => "_messages" },
  }.freeze

  def pedir(caminho, adapter: nil, perfil: "administrador")
    sign_in(vestir_perfil(perfil(perfil)))
    buscar(caminho, adapter: adapter)
  end

  def buscar(caminho, adapter: nil)
    get caminho, params: { adapter: adapter }.compact, xhr: true, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
    [response.status, comparavel(response.body)]
  rescue StandardError => e
    [e.class.name, nil]
  end

  # Fora da comparação: o que muda entre dois pedidos iguais (token de
  # formulário, id sorteado, endereço de objeto na memória) e o endereço do
  # próprio pedido, que a página repete.
  def comparavel(corpo)
    corpo.gsub(/\?adapter[^"'\\&]*/, "").gsub(/(name=\\?"authenticity_token\\?" value=\\?")[^"\\]+/, '\1')
      .gsub(/0x\h{16}/, "0x").gsub(/\d{10,}/, "N")
  end

  it "poe a conferencia na frente da gem" do
    ancestrais = ActionController::Base.ancestors
    expect(ancestrais.index(ActiveScaffoldAdapter)).to be < ancestrais.index(ActiveScaffold::ActionController)
  end

  describe "no scaffold interno" do
    { "lista" => "/levels", "lista em JS" => "/levels.js", "cadastro novo" => "/levels/new" }.each do |tela, caminho|
      FORA_DA_LISTA.each do |descricao, nome|
        it "ignora #{descricao} (#{tela})" do
          controle = pedir(caminho)
          expect(controle.first).to eq(200)
          expect(pedir(caminho, adapter: nome)).to eq(controle)
        end
      end
    end

    it "ignora em toda lista o nome fora dos dois" do
      Rails.application.eager_load!
      mudaram = {}
      conferidas = 0
      # Entra uma vez só: cada entrada grava uma versão, que a lista de versões mostra.
      pedir("/levels")
      RouteProbe.routes.each do |rota|
        next unless rota.verb == "GET" && rota.action == "index" && rota.journey.required_parts.empty?
        next unless "#{rota.controller.camelize}Controller".safe_constantize&.uses_active_scaffold?

        caminho = route_path(rota, id: nil)
        controle = buscar(caminho)
        next unless controle.first == 200

        conferidas += 1
        resposta = buscar(caminho, adapter: "_messages")
        mudaram[caminho] = resposta.first unless resposta == controle
      end

      expect(conferidas).to be > 60
      expect(mudaram).to eq({})
    end

    it "embrulha a resposta que abre dentro da lista (controle)" do
      status, corpo = pedir("/levels/new", adapter: "_list_inline_adapter")
      expect(status).to eq(200)
      expect(corpo).to match(/\A\s*<tr class="inline-adapter"/)
      expect(corpo).to include("record[name]")
    end

    it "embrulha a resposta que abre em janela (controle)" do
      status, corpo = pedir("/levels/new", adapter: "_popup_adapter")
      expect(status).to eq(200)
      expect(corpo).to match(/\A\s*<div class="active-scaffold"/)
      expect(corpo).to include("record[name]")
    end

    it "embrulha a lista aninhada (controle)" do
      status, corpo = pedir(
        "/enrollments?parent_scaffold=students&association=enrollments&student_id=#{@st_b.id}",
        adapter: "_list_inline_adapter"
      )
      expect(status).to eq(200)
      expect(corpo).to match(/\A\s*<tr class="inline-adapter"/)
      expect(corpo).to include("active-scaffold-header")
    end
  end

  describe "na pagina publica da candidatura" do
    before(:each) do
      processo = FactoryBot.create(
        :admission_process, simple_url: "envoltorio",
        start_date: Date.current - 1.day, end_date: Date.current + 10.days
      )
      candidatura = FactoryBot.create(:admission_application, admission_process: processo)
      enter_application(candidatura)
      @pagina = admission_apply_path(admission_id: processo.simple_id, id: candidatura.token)
    end

    FORA_DA_LISTA.each do |descricao, nome|
      it "ignora #{descricao}" do
        controle = buscar(@pagina)
        expect(controle.first).to eq(200)
        expect(buscar(@pagina, adapter: nome)).to eq(controle)
      end
    end

    it "responde a pagina comum fora dos dois envoltorios" do
      views = Rails.root.join("app/views")
      nomes = views.glob("**/_*.erb").map { |arquivo| arquivo.relative_path_from(views).to_s.sub(/\..*/, "") }.uniq
      nomes = nomes.map { |nome| "_#{File.dirname(nome)}/#{File.basename(nome).delete_prefix("_")}" }
      controle = buscar(@pagina)

      expect(controle.first).to eq(200)
      expect(nomes.size).to be > 100
      expect(nomes.reject { |nome| buscar(@pagina, adapter: nome) == controle }).to eq([])
    end
  end
end
