# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A busca pela data de admissão oferece mês e ano, e é a mesma em quatro listas
# (EnrollmentSearchConcern). O mês em branco é lido como janeiro.
RSpec.describe "Busca de matrículas pela data de admissão", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_secretaria)], "sec.admissao@ic.uff.br", "Sec")
    { "M-MAR23" => [2023, 3], "M-JAN24" => [2024, 1], "M-MAR24" => [2024, 3], "M-DEZ24" => [2024, 12] }
      .each do |number, (year, month)|
      enrollment = FactoryBot.create(:enrollment, enrollment_number: number, admission_date: Date.new(year, month, 1))
      FactoryBot.create(:class_enrollment, enrollment: enrollment)
      request = FactoryBot.create(:enrollment_request, enrollment: enrollment)
      FactoryBot.create(:class_enrollment_request, enrollment_request: request,
        course_class: FactoryBot.create(:course_class))
    end
  end

  # As matrículas da lista filtrada pelo que os selects da busca mandam. O campo
  # do dia vai escondido, com 1.
  def found(list, search)
    get list, params: { search: search }, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
    expect(response).to have_http_status(:ok)
    response.body.scan(/M-[A-Z]{3}\d\d/).uniq.sort
  end

  def admission(year, month)
    { admission_date: { year: year, month: month, day: "1" } }
  end

  %w[/enrollments /class_enrollments /enrollment_requests /class_enrollment_requests].each do |list|
    describe list do
      it "oferece o mês em branco, que é o que vem escolhido (controle)" do
        get "#{list}/show_search"
        months = Nokogiri::HTML(response.body).css("select[name='search[admission_date][month]'] option")
        expect(months.map { |option| option["value"] }).to eq(["", *("1".."12")])
        expect(months.select { |option| option["selected"] }).to be_empty
      end

      it "com ano e mês, acha as admitidas no mês (controle)" do
        expect(found(list, admission("2024", "3"))).to eq(%w[M-MAR24])
        expect(found(list, admission("2024", "12"))).to eq(%w[M-DEZ24])
      end

      it "só com o ano, acha as admitidas no ano inteiro", pending: "issue #844" do
        expect(found(list, admission("2024", ""))).to eq(%w[M-DEZ24 M-JAN24 M-MAR24])
      end
    end
  end

  # O select só manda de 1 a 12; o resto chega pela URL.
  %w[13 0 abc].each do |month|
    it "não responde erro interno ao mês impossível #{month}", pending: "issue #844" do
      found("/enrollments", admission("2024", month))
    end
  end

  # A busca por etapa atrasada tem um select para o dia, outro para o mês e outro
  # para o ano: 31 de fevereiro se escolhe na tela.
  describe "por etapa atrasada" do
    def delayed(day)
      { delayed_phase: { phase: "all", day: day, month: "2", year: "2026" } }
    end

    it "aceita o último dia de fevereiro (controle)" do
      found("/enrollments", delayed("28"))
    end

    it "não responde erro interno a 31 de fevereiro", pending: "issue #844" do
      found("/enrollments", delayed("31"))
    end
  end
end
