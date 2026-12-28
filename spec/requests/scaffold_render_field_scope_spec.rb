# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O campo que se atualiza dentro de um subformulário (update_columns) pede o
# campo novo por POST render_field, e o scope diz onde a linha está no
# formulário pai: [scholarship_durations][12] é a alocação 12 da matrícula.
# Aqui se cobra que o scope só ande por associação, só alcance registro que o
# usuário lê, e só termine em registro do scaffold que responde; e que o pedido
# que não aponta para campo nenhum do formulário volte vazio, sem erro
# (config/initializers/active_scaffold_render_field_scope.rb).
RSpec.describe "Scope do campo de subformulario", type: :request do
  include AbilityDataset
  include RouteProbe

  before(:each) { build_ability_dataset }

  # Entra a cada pedido: o que levanta exceção não grava a sessão.
  def pedir(perfil, caminho, params = {}, verbo: :post)
    sign_in vestir_perfil(perfil(perfil))
    process verbo, caminho, params: params, xhr: true, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
    response.status
  rescue StandardError => e
    e.class.name
  end

  def scaffolds
    Rails.application.eager_load!
    ApplicationController.descendants.select do |controller|
      controller.include?(ActiveScaffold::Actions::Core) && controller.active_scaffold_config
    end
  end

  def registro_do_campo
    controller.instance_variable_get(:@record)
  end

  PROFESSOR = "professor (sem lançamento de nota)"

  describe "com parte que nao e associacao" do
    # Um método do aluno que não é associação; anota se o scope o chamou.
    before(:each) do
      @chamadas = chamadas = []
      Student.define_method(:fora_do_formulario) do
        chamadas << id
        self
      end
      @matricula = @enr_b_aprovada
      @da_matricula = {
        parent_controller: "enrollments", parent_id: @matricula.id, scope: "[student][fora_do_formulario]",
      }
    end
    after(:each) { Student.remove_method(:fora_do_formulario) }

    it "nao a chama em scaffold nenhum, e o campo responde" do
      desfechos = {}
      rotas = RouteProbe.routes.select do |rota|
        rota.verb == "POST" && rota.action == "render_field" && rota.journey.required_parts.empty?
      end
      rotas.each do |rota|
        classe = "#{rota.controller.camelize}Controller".safe_constantize
        next unless classe&.include?(ActiveScaffold::Actions::Core)

        caminho = route_path(rota, id: nil)
        coluna = classe.active_scaffold_config.columns.first.name
        desfechos[caminho] = pedir("administrador", caminho, @da_matricula.merge(column: coluna, value: ""))
      end

      expect(desfechos.size).to be > 60
      expect(@chamadas).to eq([])
      expect(desfechos.reject { |_, desfecho| desfecho == 200 }).to eq({})
    end

    it "nao a chama, seja qual for o scaffold e o modelo do registro pai" do
      chamadas = []
      acharam = scaffolds.select do |classe|
        pai = classe.active_scaffold_config.model.new
        pai.define_singleton_method(:fora_do_formulario) do
          chamadas << self.class.name
          self
        end
        classe.new.send(:find_from_scope, pai, "[fora_do_formulario]")
      end

      expect(chamadas).to eq([])
      expect(acharam).to eq([])
    end

    it "nao a chama para quem so le o pai" do
      desfecho = pedir(PROFESSOR, "/levels/render_field", @da_matricula.merge(column: "name", value: ""))

      expect(@chamadas).to eq([])
      expect(desfecho).to eq(200)
    end

    it "nao a chama depois de uma linha de colecao" do
      pedido = {
        column: "name", value: "", parent_controller: "students", parent_id: @matricula.student_id,
        scope: "[enrollments][#{@matricula.id}][student][fora_do_formulario]",
      }
      desfecho = pedir("administrador", "/levels/render_field", pedido)

      expect(@chamadas).to eq([])
      expect(desfecho).to eq(200)
    end

    it "nao a chama no registro que o formulario pai ainda nao gravou" do
      pedido = {
        column: "research_area", parent_controller: "enrollments", scope: "[student][fora_do_formulario]",
        record: { student: @matricula.student_id.to_s },
      }
      pedir("administrador", "/enrollments/render_field", pedido)

      expect(@chamadas).to eq([])
    end
  end

  # A coluna é do scaffold que responde; em registro de outra classe, o mesmo
  # nome pode ser uma associação, e atribuir a ela grava.
  describe "que termina em registro de outra classe" do
    before(:each) do
      @inscricao = @labels.key("ce_b_atual")
      @turma = @inscricao.course_class
      FactoryBot.create(:allocation, course_class: @turma)
      @da_inscricao = { scope: "[course_class]", parent_controller: "class_enrollments", parent_id: @inscricao.id }
    end

    it "nao atribui o campo a ele" do
      pedir(PROFESSOR, "/class_enrollment_requests/render_field", @da_inscricao.merge(column: "allocations", value: [""]))

      expect(@turma.allocations.reload.size).to eq(1)
    end

    it "controle: o scaffold da classe dele o alcanca" do
      desfecho = pedir(PROFESSOR, "/course_classes/render_field", @da_inscricao.merge(column: "name", value: "Outro"))

      expect(desfecho).to eq(200)
      expect(registro_do_campo).to eq(@turma)
      expect(@turma.reload.name).not_to eq("Outro")
    end
  end

  # O professor lê o aluno, e das candidaturas dele só a que tem pendência sua.
  describe "que passa por registro do banco" do
    def candidatura_do_campo(rotulo)
      candidatura = @labels.key(rotulo)
      candidatura.update_column(:student_id, @st_b.id)
      pedido = {
        column: "name", value: "", scope: "[admission_applications][#{candidatura.id}]",
        parent_controller: "students", parent_id: @st_b.id,
      }
      expect(pedir(PROFESSOR, "/admission_applications/render_field", pedido)).to eq(200)
      [registro_do_campo, candidatura]
    end

    it "nao alcanca o que o usuario nao le" do
      do_campo, = candidatura_do_campo("app_sem")
      expect(do_campo).to be_a_new(Admissions::AdmissionApplication)
    end

    it "alcanca a linha nova, que ainda nao tem o que conferir" do
      aluno = Student.new
      allow(aluno).to receive(:authorized_for?).and_return(false)
      expect(StudentsController.new.send(:find_from_scope, Enrollment.new(student: aluno), "[student]")).to be(aluno)
    end

    it "controle: alcanca o que ele le" do
      do_campo, candidatura = candidatura_do_campo("app_pendente")
      expect(do_campo).to eq(candidatura)
    end
  end

  # O pedido de campo que o formulário não tem. A gem já responde sem campo
  # nenhum à coluna que o scaffold não conhece; aqui a resposta é a mesma, sem
  # exceção e, portanto, sem e-mail de erro.
  describe "que nao aponta para campo nenhum do formulario" do
    before(:each) do
      ActionMailer::Base.deliveries.clear
      ExceptionNotifier.register_exception_notifier(
        :email, Rails.application.config.x.error_email.merge(exception_recipients: %w[erros@example.com])
      )
      expect(pedir("administrador", "/levels/render_field", { column: "nao_existe", value: "" })).to eq(200)
      @sem_campo = [200, response.media_type, response.body]
    end
    after(:each) { ExceptionNotifier.unregister_exception_notifier(:email) }

    # O ambiente de teste não monta o middleware que notifica a exceção: o
    # exemplo faz o que ele faria.
    def desfecho_com_aviso(caminho, params)
      sign_in vestir_perfil(perfil("administrador"))
      ActionMailer::Base.deliveries.clear
      post caminho, params: params, xhr: true, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
      [response.status, response.media_type, response.body]
    rescue StandardError => e
      ExceptionNotifier.notify_exception(e, env: request.env)
      e.class.name
    end

    def espera_sem_campo(caminho, params)
      contagens = -> { [ScholarshipDuration, ClassEnrollmentRequest, Enrollment, Allocation].map(&:count) }
      antes = contagens.call
      expect(desfecho_com_aviso(caminho, params)).to eq(@sem_campo)
      expect(ActionMailer::Base.deliveries).to be_empty
      expect(contagens.call).to eq(antes)
    end

    {
      "com caminho que termina em outra classe" => "[course_class]",
      "com caminho que nao existe" => "[nao_existe]",
    }.each do |descricao, scope|
      it "responde sem campo a coluna que o registro novo nao tem, #{descricao}" do
        espera_sem_campo("/class_enrollment_requests/render_field", {
          column: "allocations", value: [""], scope: scope,
          parent_controller: "class_enrollments", parent_id: @labels.key("ce_b_atual").id,
        })
      end
    end

    it "responde sem campo a coluna que o registro novo nao tem, no formulario do proprio scaffold" do
      espera_sem_campo("/class_enrollment_requests/render_field", { column: "allocations", value: [""] })
    end

    LINHA = {
      column: "scholarship", scope: "[scholarship_durations][12]", parent_controller: "enrollments",
    }.freeze

    {
      "sem as linhas" => { record: { level: "" } },
      "com outra linha" => { record: { scholarship_durations: { "13" => { scholarship: "" } } } },
      "so com a marca de linhas vazias" => { record: { scholarship_durations: { "0" => "" } } },
      "com texto no lugar da linha" => { record: { scholarship_durations: { "12" => "x" } } },
      "com texto no lugar das linhas" => { record: { scholarship_durations: "x" } },
      "com texto no lugar do formulario" => { record: "x" },
      "sem o formulario" => {},
      "sem o formulario, com o caminho fora do formato" => { scope: "_enrollment" },
    }.each do |descricao, formulario|
      it "responde sem campo ao envio #{descricao}" do
        espera_sem_campo("/scholarship_durations/render_field", LINHA.merge(formulario))
      end
    end

    it "responde sem campo ao envio sem a linha, com a matricula ja gravada" do
      espera_sem_campo(
        "/scholarship_durations/render_field",
        LINHA.merge(parent_id: @enr_b_aprovada.id, record: { level: "" })
      )
    end

    {
      "vazio" => "", "so de colchetes" => "[]", "em conjunto" => { a: "b" }, "em lista" => ["[student]"],
    }.each do |descricao, scope|
      it "responde sem campo ao caminho #{descricao}" do
        espera_sem_campo(
          "/scholarship_durations/render_field", LINHA.merge(scope: scope, record: { level: "" })
        )
      end
    end

    it "controle: o envio com a linha responde com o campo" do
      desfecho = desfecho_com_aviso(
        "/scholarship_durations/render_field",
        LINHA.merge(record: { scholarship_durations: { "12" => { scholarship: "" } } })
      )
      expect(desfecho.first).to eq(200)
      expect(desfecho.last).to include("render_form_field", "end_date__scholarship_durations_12")
    end

    it "controle: a linha gravada que o envio nao traz de volta e a do banco" do
      alocacao = FactoryBot.create(:scholarship_duration, enrollment: FactoryBot.create(:enrollment))
      desfecho = desfecho_com_aviso("/scholarship_durations/render_field", LINHA.merge(
        scope: "[scholarship_durations][#{alocacao.id}]", parent_id: alocacao.enrollment_id, record: { level: "" }
      ))
      expect(desfecho.first).to eq(200)
      expect(desfecho.last).to include("render_form_field")
      expect(registro_do_campo.id).to eq(alocacao.id)
    end

    it "controle: a excecao que sobe do pedido vira e-mail de erro" do
      desfecho = desfecho_com_aviso("/levels/render_field", {
        column: "name", value: "", scope: "[student]", parent_controller: "nao_existe",
      })
      expect(desfecho).to eq("NameError")
      expect(ActionMailer::Base.deliveries.map(&:to)).to eq([%w[erros@example.com]])
    end
  end

  # Controles: o que as telas mandam.
  describe "como as telas o mandam" do
    before(:each) do
      @nivel = FactoryBot.create(:level, default_duration: 24)
      @bolsa = FactoryBot.create(:scholarship, level: @nivel, start_date: Date.new(2020, 1, 1), end_date: Date.new(2030, 12, 31))
    end

    # Os endereços que o formulário traz nos campos que se atualizam.
    def enderecos(html)
      html = html.gsub('\\"', '"').gsub("\\/", "/")
      html.scan(/data-update_url="([^"]+)"/).flatten.map { |url| CGI.unescapeHTML(url) }
    end

    def scope_de(url)
      Rack::Utils.parse_nested_query(URI(url).query)["scope"]
    end

    def formulario(linha)
      {
        record: {
          "admission_date(1i)" => "2024", "admission_date(2i)" => "3", "admission_date(3i)" => "1",
          "level" => @nivel.id.to_s, "scholarship_durations" => linha,
        },
      }
    end

    it "calcula a data de fim na linha nova da matricula nova" do
      expect(pedir("administrador", "/enrollments/new", verbo: :get)).to eq(200)
      url = enderecos(response.body).find { |endereco| scope_de(endereco)&.start_with?("[scholarship_durations][") }
      id = scope_de(url)[/\d+/]

      expect(pedir("administrador", url, formulario(id => { scholarship: @bolsa.id.to_s }))).to eq(200)
      expect(registro_do_campo).to be_a_new(ScholarshipDuration)
      expect(registro_do_campo.enrollment.level).to eq(@nivel)
      expect(registro_do_campo.end_date).to eq(Date.new(2026, 2, 28))
    end

    it "calcula a data de fim na linha que ja existe" do
      matricula = FactoryBot.create(:enrollment, level: @nivel, admission_date: Date.new(2024, 3, 1))
      alocacao = FactoryBot.create(
        :scholarship_duration, enrollment: matricula, scholarship: @bolsa,
        start_date: Date.new(2024, 3, 1), end_date: Date.new(2025, 1, 31)
      )
      expect(pedir("administrador", "/enrollments/#{matricula.id}/edit", verbo: :get)).to eq(200)
      url = enderecos(response.body).find { |endereco| scope_de(endereco) == "[scholarship_durations][#{alocacao.id}]" }
      linha = { alocacao.id.to_s => { id: alocacao.id.to_s, scholarship: @bolsa.id.to_s } }

      expect(pedir("administrador", url, formulario(linha))).to eq(200)
      expect(registro_do_campo.id).to eq(alocacao.id)
      expect(registro_do_campo.end_date).to eq(Date.new(2026, 2, 28))
      expect(alocacao.reload.end_date).to eq(Date.new(2025, 1, 31))
    end

    # A linha gravada volta no formulário com o id, e a gem trabalha numa cópia
    # dela em memória. Nenhum papel lê alocação sob condição; a regra que nega
    # uma delas à secretaria é deste exemplo.
    describe "na linha enviada com id" do
      before(:each) do
        @alocacao = FactoryBot.create(
          :scholarship_duration, scholarship: @bolsa, start_date: Date.new(2024, 3, 1), end_date: Date.new(2025, 1, 31),
          enrollment: FactoryBot.create(:enrollment, level: @nivel, admission_date: Date.new(2024, 3, 1))
        )
      end

      def enviar_linha(id)
        url = "/scholarship_durations/render_field?" + {
          column: "scholarship", scope: "[scholarship_durations][#{id}]",
          parent_controller: "enrollments", parent_id: @alocacao.enrollment_id,
        }.to_query
        pedir("secretaria", url, formulario(id.to_s => { id: id.to_s, scholarship: @bolsa.id.to_s }))
      end

      def negar_leitura_da_alocacao
        id = @alocacao.id
        allow(Ability).to receive(:new).and_wrap_original do |original, *args|
          original.call(*args).tap { |ability| ability.cannot(:read, ScholarshipDuration, id: id) }
        end
      end

      it "nao alcanca o registro que o usuario nao le" do
        negar_leitura_da_alocacao

        expect(enviar_linha(@alocacao.id)).to eq(403)
        expect(registro_do_campo).to be_nil
      end

      it "controle: alcanca o que ele le, com os dados do banco" do
        expect(enviar_linha(@alocacao.id)).to eq(200)
        expect(registro_do_campo.id).to eq(@alocacao.id)
        expect(registro_do_campo.start_date).to eq(@alocacao.start_date)
        expect(registro_do_campo.end_date).to eq(Date.new(2026, 2, 28))
      end

      it "trata como linha nova o id que nao existe no banco" do
        inexistente = ScholarshipDuration.maximum(:id) + 1000

        expect(enviar_linha(inexistente)).to eq(200)
        expect(registro_do_campo).to be_a_new(ScholarshipDuration)
        expect(registro_do_campo.start_date).to be_nil
        expect(registro_do_campo.scholarship).to eq(@bolsa)
      end
    end

    # Este formulário não segue o formato do scope (_enrollment), e o campo sai
    # de um registro novo.
    it "responde aos campos do formulario de aluno e matricula da candidatura" do
      candidatura = @labels.key("app_sem")
      expect(pedir("administrador", "/admission_applications/#{candidatura.id}/map_student_form")).to eq(200)
      urls = enderecos(response.body).select { |endereco| scope_de(endereco)&.start_with?("_enrollment") }

      expect(urls.map { |url| scope_de(url).gsub(/\d+/, "N") }.uniq)
        .to match_array(["_enrollment", "_enrollment[scholarship_durations][N]"])
      expect(urls.map { |url| pedir("administrador", url, { record_enrollment: { level: @nivel.id.to_s } }) }.uniq).to eq([200])
      expect(response.body).to include("render_form_field")
    end
  end
end
