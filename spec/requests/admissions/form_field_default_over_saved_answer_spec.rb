# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O valor padrão de um campo Seleção ou Escolha única vale para o formulário
# ainda não respondido. Na edição, _generic_select_field e _generic_radio_field
# marcam o padrão também por cima da resposta gravada, e gravar a página como
# ela abriu troca a resposta.
RSpec.describe "Campo com valor padrão na edição de formulário respondido", type: :request do
  field = Admissions::FormField
  tipos = {
    "Seleção" => [field::SELECT, { "values" => %w[Integral Parcial], "default_check" => true, "default" => "Integral" }],
    "Escolha única" => [field::RADIO, { "values" => %w[Integral Parcial], "default" => "Integral" }],
  }

  def processo_com(tipo, configuracao)
    template = create_admission_template("Inscricao", { "Regime" => { field_type: tipo, configuration: configuracao } })
    create_closed_admission_process(
      template, simple_url: "campo-com-padrao", edit_date: Date.current + 5.days
    )
  end

  def pagina_de_edicao(inscricao)
    enter_application(inscricao)
    get edit_admission_apply_path(admission_id: inscricao.admission_process.simple_id, id: inscricao.token)
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body)
  end

  def resposta_em(record)
    record["filled_form_attributes"]["fields_attributes"].values.first["value"]
  end

  tipos.each do |nome, (tipo, configuracao)|
    describe "em #{nome}, na página do candidato" do
      # Controle: sem padrão, a mesma página abre na resposta gravada.
      it "abre na resposta gravada quando o campo não tem padrão" do
        inscricao = create_application(
          processo_com(tipo, configuracao.except("default_check", "default")), fields: { "Regime" => "Parcial" }
        )

        expect(resposta_em(envio_de(pagina_de_edicao(inscricao)))).to eq("Parcial")
      end

      # Controle: o formulário ainda sem resposta abre no padrão.
      it "abre no padrão quando o campo ainda não foi respondido" do
        inscricao = create_application(processo_com(tipo, configuracao))

        expect(resposta_em(envio_de(pagina_de_edicao(inscricao)))).to eq("Integral")
      end

      it "abre na resposta gravada quando o campo tem padrão", pending: "issue #834" do
        inscricao = create_application(processo_com(tipo, configuracao), fields: { "Regime" => "Parcial" })

        expect(resposta_em(envio_de(pagina_de_edicao(inscricao)))).to eq("Parcial")
      end

      it "mantém a resposta ao gravar a página como ela abriu", pending: "issue #834" do
        inscricao = create_application(processo_com(tipo, configuracao), fields: { "Regime" => "Parcial" })
        record = envio_de(pagina_de_edicao(inscricao))

        put admission_apply_path(admission_id: inscricao.admission_process.simple_id, id: inscricao.token), params: { record: record }

        expect(response).to have_http_status(:redirect)
        expect(inscricao.filled_form.fields.reload.map(&:value)).to eq(["Parcial"])
      end
    end

    # A inscrição recusada por validação (aqui, outro campo obrigatório, só com
    # espaço) volta com o que o candidato preencheu; só o campo com padrão volta
    # trocado.
    describe "em #{nome}, na inscrição recusada por outro campo" do
      def resposta_devolvida(tipo, configuracao)
        processo = processo_com(tipo, configuracao)
        processo.update!(end_date: Date.current + 1.day)
        regime = processo.form_template.fields.sole
        obrigatorio = FactoryBot.create(:form_field, form_template: processo.form_template, name: "Obrigatorio",
          field_type: Admissions::FormField::STRING, order: 9, configuration: JSON.dump(required: true))
        inscricao = submit_application(processo, filled_form_attributes: {
          enable_submission: "1",
          fields_attributes: {
            "0" => { form_field_id: regime.id, value: "Parcial" }, "1" => { form_field_id: obrigatorio.id, value: " " },
          },
        })
        expect(response).to have_http_status(:ok)
        expect(inscricao.filled_form.is_filled).to be(false)
        resposta_em(envio_de(Nokogiri::HTML(response.body)))
      end

      # Controle do cenário.
      it "devolve o que foi escolhido quando o campo não tem padrão" do
        expect(resposta_devolvida(tipo, configuracao.except("default_check", "default"))).to eq("Parcial")
      end

      it "devolve o que foi escolhido quando o campo tem padrão", pending: "issue #834" do
        expect(resposta_devolvida(tipo, configuracao)).to eq("Parcial")
      end
    end

    describe "em #{nome}, no parecer do membro do comitê" do
      def parecer_reaberto(tipo, configuracao)
        processo = create_closed_admission_process(
          create_admission_template("Inscricao", { "Dado" => Admissions::FormField::STRING }), simple_url: "parecer-com-padrao"
        )
        ficha = create_admission_template("Parecer", { "Regime" => { field_type: tipo, configuration: configuracao } })
        fase = add_phase(processo, 1, member_form: ficha)
        membro = professor_user("membro-padrao@ic.uff.br")
        add_committee(fase, [membro])
        inscricao = create_application(processo, fields: { "Dado" => "x" }, admission_phase: fase)
        fase.create_pendencies_for_candidate(inscricao)
        create_evaluation(inscricao, fase, membro, fields: { "Regime" => "Parcial" })
        sign_in membro
        get edit_admission_application_path(inscricao)
        expect(response).to have_http_status(:ok)
        envio_de(Nokogiri::HTML(response.body)).fetch("evaluations_attributes").values.first
      end

      # Controle do cenário.
      it "reabre na resposta gravada quando o campo não tem padrão" do
        expect(resposta_em(parecer_reaberto(tipo, configuracao.except("default_check", "default")))).to eq("Parcial")
      end

      it "reabre na resposta gravada quando o campo tem padrão", pending: "issue #834" do
        expect(resposta_em(parecer_reaberto(tipo, configuracao))).to eq("Parcial")
      end
    end
  end
end
