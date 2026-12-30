# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Desfazer a consolidação apaga as pendências da fase, e é por elas que o
# avaliador enxerga a candidatura. Quem estava com o parecer aberto e só era do
# comitê dessa fase recebe "não encontrado" ao gravar; quem também é da fase
# para onde ela voltou recebe o motivo e o que digitou.
RSpec.describe "Parecer aberto quando a consolidação da fase é desfeita", type: :request do
  before(:each) do
    allow(Notifier).to receive(:send_emails).and_return([])

    parecer = create_admission_template("Parecer", { "Nota" => Admissions::FormField::STRING })
    processo = create_closed_admission_process(
      create_admission_template("Inscricao", { "Dado" => Admissions::FormField::STRING }), simple_url: "fase-desfeita"
    )
    @primeira, @segunda = [1, 2].map { |ordem| add_phase(processo, ordem, name: "Etapa #{ordem}", member_form: parecer) }
    @das_duas = professor_user("das-duas@ic.uff.br")
    @da_segunda = professor_user("da-segunda@ic.uff.br")
    add_committee(@primeira, [@das_duas])
    add_committee(@segunda, [@das_duas, @da_segunda])
    @inscricao = create_application(processo, fields: { "Dado" => "x" }, admission_phase: @segunda)
    @segunda.create_pendencies_for_candidate(@inscricao)
  end

  # O envio da edição aberta por `membro`, com a nota digitada.
  def parecer_digitado(membro)
    sign_in membro
    get edit_admission_application_path(@inscricao)
    expect(response).to have_http_status(:ok)
    record = envio_de(Nokogiri::HTML(response.body))
    record.fetch("evaluations_attributes").each_value do |parecer|
      parecer["filled_form_attributes"]["fields_attributes"].each_value { |campo| campo["value"] = "nota digitada" }
    end
    record
  end

  def gravar(record)
    patch admission_application_path(@inscricao), params: { record: record }
  end

  # Controle: sem desfazer, o parecer de quem é só da segunda fase grava.
  it "grava o parecer com a candidatura ainda na fase" do
    gravar(parecer_digitado(@da_segunda))

    expect(response).to have_http_status(:redirect)
    expect(@inscricao.evaluations.find_by!(user: @da_segunda).filled_form.fields.map(&:value)).to eq(["nota digitada"])
  end

  { "também é da fase anterior" => [:@das_duas, {}],
    "só era da fase desfeita" => [:@da_segunda, { pending: "issue #840" }],
  }.each do |quem, (membro, marca)|
    it "diz que nada foi gravado e devolve o que digitou a quem #{quem}", **marca do
      record = parecer_digitado(instance_variable_get(membro))
      @inscricao.undo_consolidation
      expect(@inscricao.reload.admission_phase).to eq(@primeira)

      gravar(record)

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Nada foi gravado", "nota digitada")
    end
  end
end
