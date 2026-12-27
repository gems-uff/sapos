# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A lista aninhada do active_scaffold parte de um registro pai de outro
# scaffold: por associação (association=<coluna>), como as matrículas de um
# aluno, ou por escopo nomeado (named_scope=<nome>), que o scaffold do pai
# declara com config.nested.add_scoped_link. O SAPOS só usa a primeira forma.
# Aqui se cobra que a lista só aceite o escopo que o scaffold do pai declara, e
# ignore o resto (config/initializers/active_scaffold_nested_scope.rb).
RSpec.describe "Escopo de lista aninhada vindo da URL", type: :request do
  include ActiveSupport::Testing::TimeHelpers
  include AbilityDataset
  include RouteProbe

  before(:each) do
    travel_to GoldenMaster::FROZEN_AT
    build_ability_dataset
  end
  after(:each) { travel_back }

  def scaffolds
    Rails.application.eager_load!
    ApplicationController.descendants.select do |controller|
      controller.include?(ActiveScaffold::Actions::Core) && controller.active_scaffold_config
    end
  end

  def aninhamento(pai, extra)
    { parent_scaffold: pai.controller_path, pai.active_scaffold_config.model.name.foreign_key => "1" }.merge(extra)
  end

  def aninhada(modelo, pai, extra)
    ActiveScaffold::DataStructures::NestedInfo.get(modelo, ActionController::Parameters.new(aninhamento(pai, extra)))
  end

  def linhas
    Nokogiri::HTML(response.body).css("tr.record[data-refresh]").map { |linha| linha["data-refresh"].to_i }
  end

  # Entra a cada pedido: o que levanta exceção não grava a sessão. Sem o rastro
  # de login do Devise, que grava uma versão do usuário a cada entrada: a lista
  # de versões mudaria entre os dois pedidos que se comparam.
  def pedir(user, caminho, params = {}, verbo: :get)
    sign_in user
    process verbo, caminho, params: params, xhr: verbo != :get,
      env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR, "devise.skip_trackable" => true }
    response.status
  rescue StandardError => e
    e.class.name
  end

  describe "que o scaffold do pai nao declara" do
    # Um método do aluno que nenhum scaffold declara como escopo; anota se a
    # lista o chamou.
    before(:each) do
      @chamadas = chamadas = []
      Student.define_method(:escopo_nao_declarado) do
        chamadas << id
        Student.all
      end
      @pedido = { parent_scaffold: "students", student_id: @st_b.id, named_scope: "escopo_nao_declarado" }
    end
    after(:each) { Student.remove_method(:escopo_nao_declarado) }

    it "nao e chamado por lista nenhuma, que abre como sem ele" do
      admin = vestir_perfil(perfil("administrador"))
      chamaram = []
      divergiram = []
      conferidos = 0
      indices = RouteProbe.routes.select { |rota| rota.action == "index" && rota.journey.required_parts.empty? }
      indices.uniq(&:controller).each do |rota|
        controller = "#{rota.controller.camelize}Controller".safe_constantize
        next unless controller&.include?(ActiveScaffold::Actions::Core)

        caminho = route_path(rota, id: nil)
        next unless pedir(admin, caminho) == 200

        sem_escopo = linhas
        conferidos += 1
        @chamadas.clear
        desfecho = pedir(admin, caminho, @pedido)
        chamaram << caminho if @chamadas.any?
        divergiram << "#{caminho} (#{desfecho})" unless desfecho == 200 && linhas == sem_escopo
      end

      expect(conferidos).to be > 60
      expect(chamaram).to eq([])
      expect(divergiram).to eq([])
    end

    it "nao e chamado na ficha, no formulario nem na gravacao" do
      admin = vestir_perfil(perfil("administrador"))
      nivel = Level.first
      desfechos = {}
      ["/levels/#{nivel.id}", "/levels/new", "/levels/#{nivel.id}/edit", "/levels/show_search"].each do |caminho|
        desfechos[caminho] = pedir(admin, caminho, @pedido)
      end
      novo = @pedido.merge(record: { name: "NivelNovo", default_duration: "12" })
      desfechos[:cria] = pedir(admin, "/levels", novo, verbo: :post)
      mudado = @pedido.merge(record: { name: "NivelMudado" })
      desfechos[:altera] = pedir(admin, "/levels/#{nivel.id}", mudado, verbo: :patch)

      expect(@chamadas).to eq([])
      expect(desfechos.values.uniq).to eq([200])
      expect(Level.find_by(name: "NivelNovo")).not_to be_nil
      expect(nivel.reload.name).to eq("NivelMudado")
    end

    it "nao e chamado para quem so le o pai" do
      professor = vestir_perfil(perfil("professor (sem lançamento de nota)"))
      expect(Ability.new(professor).can?(:read, @st_b)).to be(true)
      expect(Ability.new(professor).can?(:update, @st_b)).to be(false)

      desfecho = pedir(professor, "/levels", @pedido)

      expect(@chamadas).to eq([])
      expect(desfecho).to eq(200)
    end

    it "e ignorado seja qual for o scaffold do pai" do
      aceitaram = scaffolds.reject do |pai|
        aninhada(Level, pai, named_scope: "escopo_nao_declarado").nil? && aninhada(Level, pai, named_scope: "to_s").nil?
      end

      expect(scaffolds.size).to be > 60
      expect(aceitaram.map(&:name)).to eq([])
    end

    it "e ignorado em branco ou em forma de hash ou de lista" do
      admin = vestir_perfil(perfil("administrador"))
      ["", { "a" => "b" }, ["escopo_nao_declarado"]].each do |valor|
        expect([valor, pedir(admin, "/levels", @pedido.merge(named_scope: valor))]).to eq([valor, 200])
      end
      expect(@chamadas).to eq([])
    end
  end

  # Um scaffold do pai que declara um escopo, pela chamada da própria gem.
  describe "que o scaffold do pai declara" do
    before(:each) do
      config = ActiveScaffold::Config::Core.new(:student)
      allow(StudentsController).to receive(:active_scaffold_config).and_return(config)
      StudentsController.class_exec { config.configure { |c| c.nested.add_scoped_link :enrollments } }
    end

    it "controle: vale" do
      aceita = aninhada(Enrollment, StudentsController, named_scope: "enrollments")

      expect(aceita).to be_a(ActiveScaffold::DataStructures::NestedInfoScope)
      expect(aceita.scope).to eq(:enrollments)
    end

    it "vale so ele, pelo nome inteiro" do
      outros = %w[scholarships enroll enrollments_x x_enrollments Enrollments]
      aceitos = outros.select { |nome| aninhada(Enrollment, StudentsController, named_scope: nome) }

      expect(aceitos).to eq([])
    end
  end

  # Controles: a lista aninhada por associação, a que o SAPOS usa.
  describe "por associacao" do
    it "abre todas as que as listas oferecem" do
      admin = vestir_perfil(perfil("administrador"))
      oferecidas = RouteProbe.routes
        .select { |rota| rota.action == "index" && rota.journey.required_parts.empty? }
        .uniq(&:controller).flat_map do |rota|
          controller = "#{rota.controller.camelize}Controller".safe_constantize
          next [] unless controller&.include?(ActiveScaffold::Actions::Core)
          next [] unless pedir(admin, route_path(rota, id: nil)) == 200

          links = Nokogiri::HTML(response.body).css("a[href*='parent_scaffold=']").map { |a| a["href"] }
          links.uniq { |href| href.gsub(/\d+/, "N") }
        end

      falharam = oferecidas.reject { |href| pedir(admin, href) == 200 && request.params[:parent_scaffold] && controller.send(:nested?) }
      expect(oferecidas.size).to be > 20
      expect(falharam).to eq([])
    end

    it "traz so as matriculas do aluno" do
      admin = vestir_perfil(perfil("administrador"))
      pedido = { parent_scaffold: "students", student_id: @st_a.id, association: "enrollments" }

      expect(pedir(admin, "/enrollments", pedido)).to eq(200)
      expect(linhas).to match_array([@enr_a_aprovada.id, @enr_a_aberta.id])
      expect(pedir(admin, "/enrollments")).to eq(200)
      expect(linhas).to include(@enr_b_aprovada.id, @enr_b_reprovada.id)
    end

    it "nao muda com um escopo junto na URL" do
      admin = vestir_perfil(perfil("administrador"))
      pedido = { parent_scaffold: "students", student_id: @st_a.id, association: "enrollments", named_scope: "to_s" }

      expect(pedir(admin, "/enrollments", pedido)).to eq(200)
      expect(linhas).to match_array([@enr_a_aprovada.id, @enr_a_aberta.id])
    end

    # A ficha da candidatura embute quatro listas aninhadas
    # (Admissions::AdmissionApplicationsHelper).
    it "traz so as cartas, os resultados e as avaliacoes da candidatura" do
      admin = vestir_perfil(perfil("administrador"))
      candidatura = @labels.key("app_sem")
      {
        "/letter_requests" => ["letter_requests", %w[carta_app_sem]],
        "/admission_phase_results" => ["results", %w[resultado_app_sem]],
        "/admission_phase_evaluations" => ["evaluations", %w[avaliacao_professor avaliacao_outro]],
        "/admission_ranking_results" => ["rankings", %w[ranking_app_sem]],
      }.each do |caminho, (associacao, esperados)|
        pedido = {
          parent_scaffold: "admissions/admission_applications",
          admission_application_id: candidatura.id, association: associacao,
        }
        expect([caminho, pedir(admin, caminho, pedido)]).to eq([caminho, 200])
        expect(linhas).to match_array(esperados.map { |rotulo| @labels.key(rotulo).id })
      end
    end
  end
end
