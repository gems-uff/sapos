# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O formulário de fase aberto antes de existir manda os campos sem id. Se ele
# já foi gravado quando esse envio chega (duas abas), o campo entra de novo no
# mesmo formulário preenchido, que fica com duas linhas dele.
RSpec.describe "Primeiro preenchimento do formulário de fase enviado duas vezes", type: :request do
  before(:each) do
    allow(Notifier).to receive(:send_emails)

    parecer = create_admission_template("Parecer", { "Nota" => Admissions::FormField::STRING })
    ficha = create_admission_template("Ficha", { "Resumo" => Admissions::FormField::STRING })
    complemento = create_admission_template("Complemento", { "Extra" => Admissions::FormField::STRING })
    @processo = create_closed_admission_process(
      create_admission_template("Inscricao", { "Dado" => Admissions::FormField::STRING }),
      simple_url: "enviado-duas-vezes", require_session: false, edit_date: Date.current + 5.days
    )
    @fase = add_phase(@processo, 1, member_form: parecer, shared_form: ficha, candidate_form: complemento, candidate_can_edit: true)
    @membro = professor_user("membro-duas-vezes@ic.uff.br")
    add_committee(@fase, [@membro])
    @inscricao = create_application(@processo, fields: { "Dado" => "x" }, admission_phase: @fase)
    @fase.create_pendencies_for_candidate(@inscricao)
  end

  # O que o navegador manda da página aberta agora, com `valor` nos campos do
  # formulário de fase de `colecao`.
  def aberta(pagina, colecao, valor)
    get pagina
    expect(response).to have_http_status(:ok)
    record = envio_de(Nokogiri::HTML(response.body))
    record.fetch(colecao).each_value do |entrada|
      entrada["filled_form_attributes"]["fields_attributes"].each_value { |campo| campo["value"] = valor }
    end
    record
  end

  formularios = {
    "o parecer do membro" => ["evaluations_attributes", "Nota", :comissao],
    "o formulário compartilhado" => ["results_attributes", "Resumo", :comissao],
    "o formulário do candidato" => ["results_attributes", "Extra", :candidato],
  }

  def paginas(quem)
    return [edit_admission_application_path(@inscricao), admission_application_path(@inscricao)] if quem == :comissao

    onde = { admission_id: @processo.simple_id, id: @inscricao.token }
    [edit_admission_apply_path(**onde), admission_apply_path(**onde)]
  end

  # As linhas do campo no formulário preenchido.
  def linhas(campo)
    Admissions::FilledFormField.joins(:form_field).where(form_fields: { name: campo }).order(:id).map(&:value)
  end

  formularios.each do |nome, (colecao, campo, quem)|
    describe nome do
      before(:each) do
        sign_in @membro if quem == :comissao
        @edicao, @gravacao = paginas(quem)
      end

      # Controle: a segunda página, aberta depois da primeira gravação, altera
      # a linha que já existe.
      it "tem uma linha por campo quando a página é aberta de novo entre os envios" do
        put @gravacao, params: { record: aberta(@edicao, colecao, "primeiro") }
        put @gravacao, params: { record: aberta(@edicao, colecao, "segundo") }

        expect(linhas(campo)).to eq(["segundo"])
      end

      it "tem uma linha por campo quando as duas páginas foram abertas antes", pending: "issue #836" do
        abas = %w[primeiro segundo].map { |valor| aberta(@edicao, colecao, valor) }
        abas.each { |record| put @gravacao, params: { record: record } }

        expect(linhas(campo).size).to eq(1)
      end
    end
  end
end
