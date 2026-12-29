# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A busca de desligamentos por data: com ano e mês, os daquele mês; só com o
# ano, os do ano. O mês sem o ano não filtra, como na busca de matrículas pela
# data de admissão.
RSpec.describe "Busca de desligamentos por mês", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-busca@ic.uff.br", "Adm")
    {
      "M-DEZ25" => Date.new(2025, 12, 1), "M-JAN26" => Date.new(2026, 1, 1),
      "M-ABR26" => Date.new(2026, 4, 1), "M-MAI26" => Date.new(2026, 5, 1),
      "M-DEZ26" => Date.new(2026, 12, 1), "M-JAN27" => Date.new(2027, 1, 1),
    }.each do |numero, data|
      matricula = FactoryBot.create(:enrollment, enrollment_number: numero, admission_date: Date.new(2024, 3, 1),
        student: FactoryBot.create(:student, name: "Aluna"))
      FactoryBot.create(:dismissal, enrollment: matricula, date: data)
    end
  end

  let(:todos) { %w[M-ABR26 M-DEZ25 M-DEZ26 M-JAN26 M-JAN27 M-MAI26] }

  # As matrículas da lista filtrada pelo que os selects da busca mandam. O campo
  # do dia vai escondido, com 1.
  def achados(ano:, mes:)
    get dismissals_path(search: { date: { year: ano, month: mes, day: "1" } })
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body).css("tr td.enrollment-column").map { |celula| celula.text.split(" - ").first.strip }.sort
  end

  it "oferece o mês e o ano, os dois com a opção em branco" do
    get show_search_dismissals_path

    expect(response).to have_http_status(:ok)
    pagina = Nokogiri::HTML(response.body)
    meses = pagina.css("select[name='search[date][month]'] option").map { |opcao| opcao["value"] }
    anos = pagina.css("select[name='search[date][year]'] option").map { |opcao| opcao["value"] }
    expect(meses).to eq(["", *("1".."12")])
    expect(anos.first).to eq("")
    expect(pagina.css("select[name='search[date][month]'] option[selected]")).to be_empty
  end

  it "acha os do mês, com ano e mês" do
    expect(achados(ano: "2026", mes: "4")).to eq(["M-ABR26"])
    expect(achados(ano: "2026", mes: "1")).to eq(["M-JAN26"])
    expect(achados(ano: "2026", mes: "12")).to eq(["M-DEZ26"])
  end

  it "não acha nada no mês sem desligamento" do
    expect(achados(ano: "2026", mes: "3")).to eq([])
  end

  it "acha os do ano inteiro, só com o ano" do
    expect(achados(ano: "2026", mes: "")).to eq(%w[M-ABR26 M-DEZ26 M-JAN26 M-MAI26])
    expect(achados(ano: "2025", mes: "")).to eq(["M-DEZ25"])
  end

  it "não filtra com o mês sem o ano, nem com os dois em branco" do
    expect(achados(ano: "", mes: "4")).to eq(todos)
    expect(achados(ano: "", mes: "")).to eq(todos)
  end

  # O select só manda de 1 a 12; o resto chega pela URL.
  ["13", "0", "-1", "abc"].each do |mes|
    it "não filtra com o mês impossível #{mes}, com ou sem ano" do
      expect(achados(ano: "2026", mes: mes)).to eq(todos)
      expect(achados(ano: "", mes: mes)).to eq(todos)
    end
  end

  %w[abc 0].each do |ano|
    it "não filtra com o ano impossível #{ano}, com ou sem mês" do
      expect(achados(ano: ano, mes: "4")).to eq(todos)
      expect(achados(ano: ano, mes: "")).to eq(todos)
      expect(achados(ano: ano, mes: "13")).to eq(todos)
    end
  end
end
