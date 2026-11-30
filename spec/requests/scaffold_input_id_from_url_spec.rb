# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O id dos campos de formulario gerado pelo active_scaffold
# (active_scaffold_input_options) so carrega da URL os caracteres de id que a
# propria gem admite em clean_id; o resto vira "-".
RSpec.describe "Id de campo de formulario montado a partir da URL", type: :request do
  include AdmissionsScenarioHelpers

  ENTRADA = "${x}`'\"<b>"

  before(:each) do
    @template = create_admission_template("Inscricao", {
      "Cidade" => Admissions::FormField::CITY
    })
  end

  def ids_do_campo_cidade(corpo)
    corpo.scan(/id="(record_value_[^"]*)"/).flatten
  end

  shared_examples "id limpo" do
    it "leva o eid da URL para o id do campo (controle)" do
      corpo = pagina(eid: "abc")
      expect(ids_do_campo_cidade(corpo)).to include(a_string_including("_abc"))
    end

    it "leva o parent_id da URL para o id do campo (controle)" do
      corpo = pagina(parent_id: "abc")
      expect(ids_do_campo_cidade(corpo)).to include(a_string_including("_abc"))
    end

    [:eid, :parent_id].each do |parametro|
      it "nao leva para a pagina o que nao e caractere de id, pelo #{parametro}" do
        corpo = pagina(parametro => ENTRADA)

        expect(ids_do_campo_cidade(corpo)).not_to be_empty
        expect(corpo).not_to include("${x}")
        expect(ids_do_campo_cidade(corpo)).to all(match(/\Arecord_value_[-_0-9a-zA-Z]*\z/))
      end
    end
  end

  context "pre-visualizacao do template, logado" do
    before(:each) do
      sign_in create_confirmed_user([FactoryBot.create(:role_administrador)])
    end

    def pagina(parametros)
      get preview_form_template_path(@template), params: parametros
      expect(response).to have_http_status(:ok)
      response.body
    end

    include_examples "id limpo"
  end

  context "inscricao publica, anonimo" do
    before(:each) do
      @process = FactoryBot.create(
        :admission_process,
        form_template: @template, simple_url: "id-url-#{SecureRandom.hex(4)}",
        start_date: Date.current - 1.day, end_date: Date.current + 10.days
      )
    end

    def pagina(parametros)
      get new_admission_apply_path(@process), params: parametros
      expect(response).to have_http_status(:ok)
      response.body
    end

    include_examples "id limpo"
  end
end
