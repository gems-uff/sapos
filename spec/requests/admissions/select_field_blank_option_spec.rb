# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A lista do campo Seleção tem sempre a opção em branco (#855). No campo não
# obrigatório ela é uma resposta: quem não mexe na lista a deixa em branco, e
# não na primeira opção. No obrigatório é preciso escolher outra. Vale em todo
# formulário preenchido: o do candidato, os da comissão, a edição pela equipe,
# a carta de recomendação e a prévia do modelo.
RSpec.describe "Opção em branco do campo Seleção", type: :request do
  opcoes = { "values" => %w[Integral Parcial] }
  compartilhado = Admissions::AdmissionPhaseResult::SHARED

  # lugar => o modelo do formulário, o formulário preenchido e quem o abre.
  lugares = {
    "na página do candidato" => {
      modelo: ->(processo, _) { processo.form_template },
      formulario: ->(inscricao, _) { inscricao.filled_form },
      entrar: ->(spec) { spec.enter_application(spec.inscricao) },
      endereco: ->(spec) { spec.edit_admission_apply_path(admission_id: spec.processo.simple_id, id: spec.inscricao.token) },
      gravacao: ->(spec) { spec.admission_apply_path(admission_id: spec.processo.simple_id, id: spec.inscricao.token) },
    },
    "no parecer individual da comissão" => {
      modelo: ->(_, fase) { fase.member_form },
      formulario: ->(inscricao, fase) { inscricao.evaluations.find_by!(admission_phase: fase).filled_form },
      entrar: ->(spec) { spec.sign_in(spec.membro) },
      endereco: ->(spec) { spec.edit_admission_application_path(spec.inscricao) },
      gravacao: ->(spec) { spec.admission_application_path(spec.inscricao) },
    },
    "no formulário compartilhado da comissão" => {
      modelo: ->(_, fase) { fase.shared_form },
      formulario: ->(inscricao, fase) { inscricao.results.find_by!(admission_phase: fase, mode: compartilhado).filled_form },
      entrar: ->(spec) { spec.sign_in(spec.membro) },
      endereco: ->(spec) { spec.edit_admission_application_path(spec.inscricao) },
      gravacao: ->(spec) { spec.admission_application_path(spec.inscricao) },
    },
    "na edição da inscrição pela equipe" => {
      modelo: ->(processo, _) { processo.form_template },
      formulario: ->(inscricao, _) { inscricao.filled_form },
      entrar: ->(spec) { spec.sign_in(spec.create_confirmed_user([FactoryBot.create(:role_administrador)])) },
      endereco: ->(spec) { spec.edit_admission_application_path(spec.inscricao, override: true) },
      gravacao: ->(spec) { spec.admission_application_path(spec.inscricao, can_edit_override: "1", override: "1") },
    },
    "na carta de recomendação" => {
      modelo: ->(processo, _) { processo.letter_template },
      formulario: ->(inscricao, _) { inscricao.letter_requests.first.filled_form },
      entrar: ->(_) { },
      endereco: ->(spec) { spec.admission_letter_path(admission_id: spec.processo.simple_id, id: spec.inscricao.letter_requests.first.access_token) },
      gravacao: ->(spec) { spec.admission_letter_path(admission_id: spec.processo.simple_id, id: spec.inscricao.letter_requests.first.access_token) },
    },
  }

  attr_reader :processo, :membro

  def inscricao
    Admissions::AdmissionApplication.find(@inscricao.id)
  end

  def modelo_com(nome, configuracao, **mais)
    create_admission_template(nome, { "Regime" => { field_type: Admissions::FormField::SELECT, configuration: configuracao } }, **mais)
  end

  # Uma inscrição com o campo Seleção em cada formulário dela. `resposta` é a
  # gravada nele; sem ela, o formulário ainda não tem a linha do campo.
  def montar(configuracao, resposta = nil)
    respostas = resposta ? { "Regime" => resposta } : {}
    allow(Notifier).to receive(:send_emails)
    carta = modelo_com("Carta", configuracao, template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER)
    @processo = create_closed_admission_process(
      modelo_com("Inscricao", configuracao), simple_url: "selecao-em-branco", edit_date: Date.current + 5.days,
      staff_can_edit: true, letter_template: carta, min_letters: 0, max_letters: 1
    )
    @fase = add_phase(@processo, 1, member_form: modelo_com("Parecer", configuracao), shared_form: modelo_com("Ficha", configuracao),
      candidate_can_edit: true)
    @membro = professor_user("selecao-membro@ic.uff.br")
    add_committee(@fase, [@membro])
    @inscricao = create_application(@processo, fields: respostas, admission_phase: @fase)
    create_evaluation(@inscricao, @fase, @membro, fields: respostas)
    create_phase_result(@inscricao, @fase, Admissions::AdmissionPhaseResult::SHARED, fields: respostas)
    formulario = FactoryBot.create(:filled_form, form_template: carta, is_filled: false)
    fill_fields(formulario, respostas)
    FactoryBot.create(:letter_request, admission_application: @inscricao, name: "Recomendador", filled_form: formulario)
    @fase.create_pendencies_for_candidate(@inscricao)
  end

  def pagina
    expect(response).to have_http_status(:ok)
    pagina_devolvida
  end

  # A lista do campo do modelo dado, na página.
  def lista(modelo, pagina)
    campo = pagina.at_css("input[name$='[form_field_id]'][value='#{modelo.fields.first.id}']")
    pagina.at_css("select[name='#{campo["name"].sub("form_field_id", "value")}']")
  end

  # Envia a página como abriu. Na edição pela equipe os formulários vêm
  # desligados, e a pessoa os habilita.
  def enviar(pagina, endereco)
    pagina.css("fieldset[disabled]").each { |grupo| grupo.remove_attribute("disabled") }
    pagina.css("input.filled-form-toggle").each { |caixa| caixa["checked"] = "checked" }
    put endereco, params: { record: envio_de(pagina) }
  end

  lugares.each do |lugar, passos|
    describe lugar do
      # A lista ao abrir: as opções dela e a que está escolhida.
      define_method(:abrir) do
        passos[:entrar].call(self)
        get passos[:endereco].call(self)
        @pagina = pagina
        ao_abrir(@pagina)
      end

      define_method(:ao_abrir) do |pagina|
        lista = lista(passos[:modelo].call(@processo, @fase), pagina)
        [lista.css("option").map { |opcao| opcao["value"] }, valor_na_pagina(lista)]
      end

      define_method(:enviar_sem_mexer) { enviar(@pagina, passos[:gravacao].call(self)) }

      define_method(:gravada) do
        passos[:formulario].call(inscricao, @fase).fields.map(&:value)
      end

      context "quando o campo não é obrigatório" do
        it "sem resposta, abre em branco e grava em branco para quem não mexe" do
          montar(opcoes)

          expect(abrir).to eq([["", "Integral", "Parcial"], ""])
          enviar_sem_mexer
          expect(response).to have_http_status(:redirect)
          expect(gravada).to eq([""])
        end

        it "com a resposta em branco já gravada, abre em branco e a mantém" do
          montar(opcoes, "")

          expect(abrir).to eq([["", "Integral", "Parcial"], ""])
          enviar_sem_mexer
          expect(response).to have_http_status(:redirect)
          expect(gravada).to eq([""])
        end

        it "com resposta, abre nela e a mantém" do
          montar(opcoes, "Parcial")

          expect(abrir.last).to eq("Parcial")
          enviar_sem_mexer
          expect(response).to have_http_status(:redirect)
          expect(gravada).to eq(["Parcial"])
        end
      end

      context "quando o campo é obrigatório" do
        obrigatoria = opcoes.merge("required" => true)

        it "sem resposta, abre em branco, recusa o envio sem escolha e volta em branco" do
          montar(obrigatoria)

          expect(abrir).to eq([["", "Integral", "Parcial"], ""])
          enviar_sem_mexer
          expect(ao_abrir(pagina)).to eq([["", "Integral", "Parcial"], ""])
          expect(response.body).to include("Regime não pode ficar em branco")
          expect(gravada).to eq([])
        end

        it "com resposta, abre nela e a mantém" do
          montar(obrigatoria, "Parcial")

          expect(abrir).to eq([["", "Integral", "Parcial"], "Parcial"])
          enviar_sem_mexer
          expect(response).to have_http_status(:redirect)
          expect(gravada).to eq(["Parcial"])
        end
      end
    end
  end

  describe "na prévia do modelo de formulário" do
    before(:each) { sign_in create_confirmed_user([FactoryBot.create(:role_administrador)]) }

    def abrir_previa(configuracao)
      @modelo = modelo_com("Previa", configuracao)
      get preview_form_template_path(@modelo)
      lista(@modelo, pagina)
    end

    def testar_validacoes
      post preview_form_template_path(@modelo), params: { record: envio_de(pagina) }
      lista(@modelo, pagina)
    end

    def valido
      I18n.t("active_scaffold.admissions/form_template.preview.valid")
    end

    it "não obrigatório: abre em branco, e em branco é válido" do
      expect(valor_na_pagina(abrir_previa(opcoes))).to eq("")
      expect(valor_na_pagina(testar_validacoes)).to eq("")
      expect(response.body).to include(valido)
    end

    it "obrigatório: abre em branco, e em branco não é válido" do
      expect(valor_na_pagina(abrir_previa(opcoes.merge("required" => true)))).to eq("")
      expect(valor_na_pagina(testar_validacoes)).to eq("")
      expect(response.body).to include("Regime não pode ficar em branco")
      expect(response.body).not_to include(valido)
    end
  end
end
