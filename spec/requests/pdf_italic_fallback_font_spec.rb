# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O Prawn procura o caractere que falta na fonte do texto em cada fonte de
# reserva, na ordem da lista e no estilo do texto. PdfHelper#new_document
# declara o itálico da FreeSerif, a quarta, em arquivos que não existem. O
# telefone está na DejaVuSans, que vem depois: em pé ele sai; em itálico a busca
# para no arquivo que falta.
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
  end

  it "gera o documento com o caractere em pé (controle)" do
    generate("Contato ☎ secretaria")
  end

  it "gera o documento com itálico só de letras comuns (controle)" do
    generate("<i>Contato secretaria</i>")
  end

  it "gera o documento com o caractere em itálico", pending: "issue #819" do
    generate("<i>Contato ☎ secretaria</i>")
  end

  it "gera o documento com o caractere em negrito itálico", pending: "issue #819" do
    generate("<b><i>Contato ☎ secretaria</i></b>")
  end
end
