# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A edição da candidatura só oferece o botão de gravar quando tem o que gravar.
# Não tem a edição que a tela não abre ("Acesso inválido"), nem a que abre só
# para leitura: a de quem é da comissão de uma fase sem formulário para
# preencher e que não deixa editar o candidato. Nas duas, o envio chegaria sem o
# conjunto `record`. A página aberta antes ainda pode mandá-lo, e ele é recusado
# com o motivo, sem virar erro. O que o servidor recusa com `record`, e de quem,
# está em admission_application_update_authorization_spec.rb.
RSpec.describe "Edição da candidatura sem o que gravar", type: :request do
  before(:each) do
    inscricao = create_admission_template("Inscricao", { "Dado" => Admissions::FormField::STRING })
    template = create_admission_template("Parecer", { "Nota" => Admissions::FormField::STRING })
    @processo = create_closed_admission_process(inscricao, simple_url: "fechada", staff_can_edit: true)
    @fase = add_phase(@processo, 1, member_form: template)
    @membro = professor_user("fechada-membro@ic.uff.br")
    add_committee(@fase, [@membro])
    @inscricao = create_application(@processo, name: "Candidata", fields: { "Dado" => "x" }, admission_phase: @fase)
    @fase.create_pendencies_for_candidate(@inscricao)
    @campo = template.fields.first
  end

  def recusa
    I18n.t("activerecord.errors.models.admissions/admission_application.update_not_allowed")
  end

  def sem_dados
    I18n.t("activerecord.errors.models.admissions/admission_application.update_without_data")
  end

  def parecer(nota)
    { evaluations_attributes: { "0" => {
      user_id: @membro.id, admission_phase_id: @fase.id,
      filled_form_attributes: {
        enable_submission: "1", fields_attributes: { "0" => { form_field_id: @campo.id, value: nota } },
      },
    } } }
  end

  def notas_gravadas
    Admissions::AdmissionApplication.find(@inscricao.id).evaluations
      .flat_map { |avaliacao| avaliacao.filled_form.fields.map(&:value) }.compact
  end

  # O navegador grava por três caminhos: xhr, o iframe da lista e a página
  # inteira.
  def gravar(caminho, **params)
    params[:iframe] = "true" if caminho == :iframe
    patch admission_application_path(@inscricao), xhr: caminho == :xhr, params: params
  end

  def abrir(caminho, **params)
    get edit_admission_application_path(@inscricao), xhr: caminho == :xhr, params: params
    expect(response).to have_http_status(:ok)
  end

  def decidir
    @inscricao.update!(status: Admissions::AdmissionApplication::APPROVED)
  end

  # Na resposta em JS o formulário vem escapado dentro do script.
  def botao_de_gravar?
    response.body.match?(/type=\\*["']submit/)
  end

  def saida?
    response.body.match?(/class=\\*["']as_cancel/)
  end

  def espera_edicao_fechada
    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Acesso inválido")
    expect(botao_de_gravar?).to be(false)
    expect(saida?).to be(true)
  end

  %i[xhr iframe html].each do |caminho|
    describe "gravando por #{caminho}" do
      it "a edição recusada volta sem o botão de gravar" do
        sign_in @membro
        decidir

        gravar(caminho, record: parecer("9"))

        expect(response.body).to include(recusa)
        espera_edicao_fechada
      end

      it "o envio seguinte, sem os campos, tem a mesma recusa" do
        sign_in @membro
        decidir
        gravar(caminho, record: parecer("9"))

        gravar(caminho)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(recusa)
        espera_edicao_fechada
        expect(notas_gravadas).to eq([])
      end

      it "controle: quem pode editar grava" do
        sign_in @membro

        gravar(caminho, record: parecer("9"))

        expect(notas_gravadas).to eq(["9"])
        expect(response.body).not_to include("Acesso inválido")
      end
    end
  end

  %i[xhr html].each do |caminho|
    describe "abrindo por #{caminho}" do
      it "não oferece o botão de gravar a quem não pode editar" do
        sign_in @membro
        decidir

        abrir(caminho)

        espera_edicao_fechada
      end

      it "não oferece o botão na edição total que o processo não permite" do
        @processo.update!(staff_can_edit: false)
        sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "fechada-admin@ic.uff.br", "Gestor")

        abrir(caminho, override: true)

        espera_edicao_fechada
      end

      it "o envio sem os campos, depois de aberta, é recusado com o motivo" do
        sign_in @membro
        decidir
        abrir(caminho)

        gravar(caminho)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(recusa)
        espera_edicao_fechada
      end

      it "controle: quem pode editar recebe o formulário com o botão" do
        sign_in @membro

        abrir(caminho)

        expect(response.body).not_to include("Acesso inválido")
        expect(botao_de_gravar?).to be(true)
        expect(saida?).to be(true)
      end
    end
  end

  { "sem record" => {}, "com record vazio" => { record: "" }, "com record de texto" => { record: "x" } }
    .each do |descricao, params|
      %i[xhr iframe html].each do |caminho|
        it "de quem pode editar, o envio #{descricao} por #{caminho} volta com o motivo e o formulário" do
          sign_in @membro

          gravar(caminho, **params)

          expect(response).to have_http_status(:ok)
          expect(response.body).to include(sem_dados)
          expect(response.body).not_to include("Acesso inválido")
          expect(botao_de_gravar?).to be(true)
          expect(notas_gravadas).to eq([])
        end
      end
    end

  # A gestão que está na comissão da fase abre a edição comum mesmo sem
  # pendência; o professor, só com a pendência que o formulário da fase cria.
  %i[role_administrador role_coordenacao role_secretaria].each do |papel|
    describe "#{papel} na comissão de fase sem nada para preencher" do
      before(:each) do
        @gestor = create_confirmed_user([FactoryBot.create(papel)], "fechada-gestor@ic.uff.br", "Gestor")
        @vazia = add_phase(@processo, 2)
        add_committee(@vazia, [@gestor], name: "Comitê da fase vazia")
        @inscricao.update!(admission_phase: @vazia)
        sign_in @gestor
      end

      %i[xhr html].each do |caminho|
        it "abrindo por #{caminho}, mostra a candidatura e só a saída" do
          abrir(caminho)

          espera_so_leitura
          expect(response.body).not_to include(sem_dados)
        end

        it "controle: abrindo por #{caminho}, tem o botão se a fase deixa editar o candidato" do
          @vazia.update!(can_edit_candidate: true)

          abrir(caminho)

          expect(botao_de_gravar?).to be(true)
          expect(campos_para_gravar?).to be(true)
        end

        it "controle: abrindo por #{caminho}, tem o botão na edição total" do
          abrir(caminho, override: true)

          expect(botao_de_gravar?).to be(true)
          expect(campos_para_gravar?).to be(true)
        end
      end

      %i[xhr iframe html].each do |caminho|
        it "o envio por #{caminho} de uma página aberta antes volta com o motivo, sem o botão" do
          gravar(caminho, can_edit_override: "", override: "")

          expect(response).to have_http_status(:ok)
          expect(response.body).to include(sem_dados)
          espera_so_leitura
        end
      end
    end
  end

  # Quem vê o parecer dos outros e não tem o próprio também só lê.
  it "não oferece o botão a quem só vê o parecer de outro membro" do
    @fase.update!(committee_can_see_other_individual: true)
    gestor = create_confirmed_user([FactoryBot.create(:role_administrador)], "fechada-gestor@ic.uff.br", "Gestor")
    add_committee(@fase, [gestor], name: "Outro comitê")
    @inscricao.pendencies.where(user: gestor).destroy_all
    sign_in gestor

    abrir(:html)

    expect(response.body).to include(@membro.name)
    espera_so_leitura
  end

  def espera_so_leitura
    expect(response.body).not_to include("Acesso inválido")
    expect(response.body).to include("Dado")
    expect(campos_para_gravar?).to be(false)
    expect(botao_de_gravar?).to be(false)
    expect(saida?).to be(true)
  end

  def campos_para_gravar?
    response.body.match?(/name=\\*["']record\[/)
  end

  # O título leva o nome do candidato, que aceita HTML. A tradução dele é vazia
  # hoje, e o exemplo a preenche para o título aparecer.
  describe "o título com o nome do candidato" do
    around(:each) do |example|
      original = I18n.t("active_scaffold.update_model", model: "%{model}")
      I18n.backend.store_translations(:"pt-BR", active_scaffold: { update_model: "Atualizar %{model}" })
      example.run
    ensure
      I18n.backend.store_translations(:"pt-BR", active_scaffold: { update_model: original })
    end

    before(:each) do
      @inscricao.update!(name: "<img src=x>")
      sign_in @membro
    end

    it "sai escapado na edição fechada" do
      decidir

      abrir(:html)

      expect(response.body).to include("Acesso inválido")
      expect(response.body).to include("Atualizar &lt;img src=x&gt;")
      expect(response.body).not_to include("<img src=x>")
    end

    it "controle: sai escapado na edição aberta" do
      abrir(:html)

      expect(response.body).to include("Atualizar &lt;img src=x&gt;")
      expect(response.body).not_to include("<img src=x>")
    end
  end
end
