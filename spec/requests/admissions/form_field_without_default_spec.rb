# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Como cada tipo de campo abre: sem resposta no formulário novo, e na resposta
# gravada na edição. A configuração traz de propósito as chaves do valor padrão
# e do placeholder, que não existem mais (#855): sobrando no banco, não respondem
# pelo candidato nem tomam o lugar do que ele gravou (#834).
RSpec.describe "Campo do formulário ao abrir", type: :request do
  field = Admissions::FormField
  opcoes = { "values" => %w[Integral Parcial] }
  padrao = { "default_check" => true, "default" => "Integral", "placeholder" => "Exemplo" }
  # tipo => [configuração, valor ao abrir sem resposta, resposta gravada]
  tipos = {
    field::STRING => [{}, nil, "Parcial"],
    field::TEXT => [{}, "", "Parcial"],
    field::NUMBER => [{}, nil, "7"],
    field::DATE => [{}, nil, "01/02/2020"],
    field::SINGLE_CHECKBOX => [{}, "0", "1"],
    field::RADIO => [opcoes, "", "Parcial"],
    field::SELECT => [opcoes.merge("required" => true), "", "Parcial"],
    field::COLLECTION_CHECKBOX => [opcoes.merge("default_values" => ["Integral"]), [""], ["", "Parcial"]],
  }

  def processo_com(tipo, configuracao)
    template = create_admission_template("Inscricao", { "Regime" => { field_type: tipo, configuration: configuracao } })
    create_closed_admission_process(template, simple_url: "campo-sem-padrao", edit_date: Date.current + 5.days)
  end

  def pagina_de_edicao(inscricao)
    enter_application(inscricao)
    get edit_admission_apply_path(admission_id: inscricao.admission_process.simple_id, id: inscricao.token)
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body)
  end

  # O que o navegador mandaria do campo se a página fosse enviada como abriu.
  def resposta_em(pagina)
    campo = envio_de(pagina)["filled_form_attributes"]["fields_attributes"].values.first
    campo["list"] || campo["value"]
  end

  tipos.each do |tipo, (configuracao, vazio, resposta)|
    describe "em #{tipo}" do
      it "abre sem resposta e sem texto de exemplo no formulário novo" do
        pagina = pagina_de_edicao(create_application(processo_com(tipo, configuracao.merge(padrao))))

        expect(resposta_em(pagina).presence).to eq(vazio.presence)
        expect(pagina.css("[placeholder]")).to be_empty
      end

      it "abre na resposta gravada" do
        inscricao = create_application(
          processo_com(tipo, configuracao.merge(padrao)), fields: { "Regime" => resposta }
        )

        expect(resposta_em(pagina_de_edicao(inscricao))).to eq(resposta)
      end
    end
  end

  # Sem a marca de obrigatório a lista não tem opção em branco, e o navegador
  # mostra a primeira.
  it "a seleção não obrigatória abre na primeira opção" do
    pagina = pagina_de_edicao(create_application(processo_com(field::SELECT, opcoes)))

    expect(pagina.css("select option").map { |opcao| opcao["value"] }).to eq(%w[Integral Parcial])
    expect(resposta_em(pagina)).to eq("Integral")
  end
end
