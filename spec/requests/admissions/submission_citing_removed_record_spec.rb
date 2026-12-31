# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A página aberta manda o id de cada pedido de carta e de cada ranking que
# mostrava. Se um deles foi removido enquanto ela estava aberta, o Rails não o
# acha ao atribuir o envio: a edição da equipe volta com a mensagem do Rails, em
# inglês, e a página do candidato vira "não encontrado".
RSpec.describe "Gravação da candidatura com registro removido depois de a página abrir", type: :request do
  before(:each) do
    allow(Notifier).to receive(:send_emails).and_return([])

    inscricao = create_admission_template("Inscricao", { "Dado" => Admissions::FormField::STRING })
    carta = create_admission_template(
      "Carta", { "Texto" => Admissions::FormField::STRING }, template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
    )
    @processo = create_closed_admission_process(
      inscricao, simple_url: "registro-removido", staff_can_edit: true,
      edit_date: Date.current + 5.days, letter_template: carta, min_letters: 0, max_letters: 3
    )
    @inscricao = create_application(@processo, fields: { "Dado" => "de antes" })
    @carta = FactoryBot.create(
      :letter_request, admission_application: @inscricao, name: "Recomendador", email: "recomendador@example.com"
    )
    ranking = FactoryBot.create(:ranking_config, name: "Ranking geral")
    FactoryBot.create(:admission_process_ranking, admission_process: @processo, ranking_config: ranking, order: 1)
    @ranking = Admissions::AdmissionRankingResult.create!(admission_application: @inscricao, ranking_config: ranking)
    @ranking.filled_form.update!(is_filled: true)
  end

  # O envio da página, com o campo da inscrição digitado e, na edição total,
  # todos os formulários habilitados.
  def aberta(caminho, **params)
    get caminho, params: params
    expect(response).to have_http_status(:ok)
    pagina = Nokogiri::HTML(response.body)
    pagina.css("fieldset[disabled]").each { |grupo| grupo.remove_attribute("disabled") }
    pagina.css("input.filled-form-toggle").each { |caixa| caixa["checked"] = "checked" }
    envio_de(pagina).tap do |record|
      record["filled_form_attributes"]["fields_attributes"].each_value { |campo| campo["value"] = "digitado" }
    end
  end

  def dado_gravado
    @inscricao.filled_form.fields.reload.map(&:value)
  end

  describe "na edição total" do
    before(:each) do
      sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-removido@ic.uff.br", "Adm")
      @record = aberta(edit_admission_application_path(@inscricao), override: true)
    end

    def gravar
      patch admission_application_path(@inscricao), params: { can_edit_override: "1", override: "1", record: @record }
    end

    # Controle do cenário.
    it "grava com a carta e o ranking no lugar" do
      gravar

      expect(response).to have_http_status(:redirect)
      expect(dado_gravado).to eq(["digitado"])
    end

    { "a carta foi removida" => :@carta, "o ranking foi removido" => :@ranking }.each do |caso, removido|
      it "não mostra a mensagem em inglês quando #{caso}", pending: "issue #841" do
        instance_variable_get(removido).destroy!

        gravar

        expect(response.body).not_to include("Couldn't find", "Couldn&#39;t find")
      end
    end
  end

  describe "na página do candidato" do
    before(:each) do
      enter_application(@inscricao)
      onde = { admission_id: @processo.simple_id, id: @inscricao.token }
      @gravacao = admission_apply_path(**onde)
      @record = aberta(edit_admission_apply_path(**onde))
    end

    # Controle do cenário.
    it "grava com a carta no lugar" do
      put @gravacao, params: { record: @record }

      expect(response).to have_http_status(:redirect)
      expect(dado_gravado).to eq(["digitado"])
    end

    it "não responde \"não encontrado\" quando a carta foi removida", pending: "issue #841" do
      @carta.destroy!

      put @gravacao, params: { record: @record }

      expect(response).not_to have_http_status(:not_found)
    end
  end
end
