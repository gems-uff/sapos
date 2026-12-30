# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O PDF da lista de matrículas imprime os critérios da busca em vigor, e lê cada
# um como o formulário de busca o manda, com todos os campos. A tela da
# candidatura abre a lista com um critério só na URL, o aluno, e o PDF pedido
# em seguida quebra.
RSpec.describe "PDF da lista de matrículas depois de uma busca", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_secretaria)], "sec.pdf.lista@ic.uff.br", "Sec")
    @enrollment = FactoryBot.create(:enrollment, enrollment_number: "M001", admission_date: Date.new(2024, 3, 1))
    @phase = FactoryBot.create(:phase, name: "Qualificação")
  end

  # O que o formulário de busca manda, com os selects como vêm.
  def form_search(changes = {})
    get show_search_enrollments_path
    fields = Nokogiri::HTML(response.body).css("[name^='search[']").reject do |field|
      %w[radio checkbox].include?(field["type"]) && field["checked"].nil?
    end
    pairs = fields.map do |field|
      chosen = field.name == "select" ? (field.at_css("option[selected]") || field.at_css("option")) : field
      [field["name"], chosen["value"].to_s]
    end
    Rack::Utils.parse_nested_query(URI.encode_www_form(pairs)).fetch("search").deep_merge(changes)
  end

  # Busca na lista e pede o PDF pelo link dela, que não leva a busca: ela fica
  # guardada na sessão.
  def pdf_after(search)
    get enrollments_path, params: { search: search }
    expect(response).to have_http_status(:ok)
    expect(response.body.include?("M001")).to be(true)
    get to_pdf_enrollments_path(format: :pdf), env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
    expect(response).to have_http_status(:ok)
    expect(response.media_type).to eq("application/pdf")
  end

  it "sai sem busca nenhuma (controle)" do
    get to_pdf_enrollments_path(format: :pdf)
    expect(response).to have_http_status(:ok)
  end

  it "sai depois da busca feita no formulário (controle)" do
    pdf_after(form_search)
    pdf_after(form_search("enrollment_number" => "M001"))
  end

  it "sai na lista que o link da candidatura abre, filtrada pelo aluno", pending: "issue #845" do
    pdf_after(student: @enrollment.student_id.to_s)
  end

  it "sai depois de uma busca só pelo número, na URL", pending: "issue #845" do
    pdf_after(enrollment_number: "M001")
  end

  describe "pela etapa realizada até uma data" do
    before(:each) do
      FactoryBot.create(:accomplishment, enrollment: @enrollment, phase: @phase, conclusion_date: Date.new(2026, 1, 10))
    end

    def accomplished(day, month)
      form_search("accomplishments" => { "phase" => @phase.id.to_s, "day" => day, "month" => month, "year" => "2026" })
    end

    it "sai com a data que existe (controle)" do
      pdf_after(accomplished("28", "2"))
    end

    # O dia, o mês e o ano são três selects: a data que não existe se escolhe na
    # tela, e a lista responde vazia.
    it "sai com a data que não existe, 31 de fevereiro", pending: "issue #845" do
      get enrollments_path, params: { search: accomplished("31", "2") }
      expect(response).to have_http_status(:ok)
      get to_pdf_enrollments_path(format: :pdf), env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
      expect(response).to have_http_status(:ok)
    end
  end
end
