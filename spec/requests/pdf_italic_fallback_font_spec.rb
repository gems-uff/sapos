# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O Prawn procura o caractere que falta na fonte do texto em cada fonte de
# reserva, na ordem da lista e no estilo do texto. A FreeSerif é a quarta: a
# letra tailandesa sai dela; o telefone está na DejaVuSans, que vem depois, e a
# busca passa pela FreeSerif para chegar lá.
RSpec.describe "Itálico no PDF com caractere das últimas fontes de reserva", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.italico@ic.uff.br", "Adm")
  end

  def generate(body)
    post reports_path, params: { record: {
      file_name: "documento", document_title: "Documento", document_body: body, expiration_in_months: "",
    } }
    expect(response).to have_http_status(:found)
    expect(Report.count).to eq(1)
    @page = PDF::Reader.new(StringIO.new(Report.last.carrierwave_file.read)).pages.first
  end

  def fonts
    @page.fonts.values.map { |font| font[:BaseFont].to_s.split("+").last }
  end

  it "gera o documento com o caractere em pé (controle)" do
    generate("Contato ☎ secretaria")
    expect(@page.text).to include("Contato ☎ secretaria")
  end

  it "gera o documento com itálico só de letras comuns (controle)" do
    generate("<i>Contato secretaria</i>")
    expect(@page.text).to include("Contato secretaria")
  end

  {
    "itálico" => ["<i>%s</i>", "FreeSerifItalic", "DejaVuSans-Oblique"],
    "negrito itálico" => ["<b><i>%s</i></b>", "FreeSerifBoldItalic", "DejaVuSans-BoldOblique"],
  }.each do |style, (markup, freeserif, dejavu)|
    it "tira da FreeSerif o caractere em #{style}" do
      generate(format(markup, "Contato ก secretaria"))
      expect(@page.text).to include("Contato ก secretaria")
      expect(fonts).to include(freeserif)
    end

    it "tira da fonte seguinte o caractere em #{style} que a FreeSerif não tem" do
      generate(format(markup, "Contato ☎ secretaria"))
      expect(@page.text).to include("Contato ☎ secretaria")
      expect(fonts).to include(dejavu)
      expect(fonts).not_to include(freeserif)
    end
  end
end
