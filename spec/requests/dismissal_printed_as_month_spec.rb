# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O desligamento e a admissão guardam mês e ano. O dia gravado é convenção, e não
# aparece onde a data é impressa. A consulta do seed que imprime o desligamento
# está em spec/lib/seeds_active_on_date_spec.rb.
RSpec.describe "Datas do desligamento e da admissão impressas em mês e ano", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-mes@ic.uff.br", "Adm")
    @matricula = FactoryBot.create(:enrollment, enrollment_number: "M-MES", admission_date: Date.new(2024, 3, 1))
    @desligamento = FactoryBot.create(:dismissal, enrollment: @matricula, date: Date.new(2026, 4, 1))
  end

  def pagina
    Nokogiri::HTML(response.body)
  end

  it "sai no rótulo do desligamento" do
    expect(@desligamento.to_label).to eq("Abril-2026")
  end

  it "não derruba o rótulo do desligamento sem data" do
    expect(Dismissal.new.to_label).to be_nil
  end

  it "sai no título do detalhe do desligamento" do
    get dismissal_path(@desligamento)
    expect(response).to have_http_status(:ok)
    expect(pagina.css("h4").map { |titulo| titulo.text.squish }).to include(a_string_including("Abril-2026"))
    expect(pagina.text).not_to match(%r{\d\d/04/2026})
  end

  it "sai na coluna da lista de matrículas (controle)" do
    get enrollments_path

    expect(response).to have_http_status(:ok)
    expect(pagina.css("td.dismissal-column").map { |celula| celula.text.squish }).to eq(["Abril-2026"])
  end

  it "sai no PDF da lista de matrículas" do
    get to_pdf_enrollments_path(format: :pdf)

    expect(response).to have_http_status(:ok)
    texto = pdf_representation(response.body)
    expect(texto).to include("M-MES")
    expect(texto).to include("Abril/2026")
    expect(texto).not_to match(%r{\d\d/04/2026})
  end

  it "a admissão sai na coluna da lista de matrículas (controle)" do
    get enrollments_path

    expect(response).to have_http_status(:ok)
    expect(pagina.css("td.admission_date-column").map { |celula| celula.text.squish }).to eq(["Março-2024"])
  end

  it "a admissão sai no PDF da lista de matrículas" do
    get to_pdf_enrollments_path(format: :pdf)

    expect(response).to have_http_status(:ok)
    texto = pdf_representation(response.body)
    expect(texto).to include("M-MES")
    expect(texto).to include("Março/2024")
    expect(texto).not_to match(%r{\d\d/03/2024})
  end
end
