# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Conferencia de fonte embutida nos PDFs da suite", type: :helper do
  # O que a conferencia anotou ao gerar um documento por new_document. Sai da
  # lista aqui, para o exemplo que gera de proposito um PDF recusado nao falhar.
  def problems_of(&content)
    config = ReportConfiguration.new(text: "Programa", signature_type: :no_signature)
    helper.extend(PdfHelper)
    helper.new_document("teste.pdf", "Título", pdf_config: config, &content)
    PdfEmbeddedFonts.problems.slice!(0..)
  end

  it "aceita o documento que so usa as fontes do SAPOS (controle)" do
    expect(problems_of { |pdf| pdf.text("corpo") }).to be_empty
  end

  it "acusa a fonte padrao do PDF, com o nome do documento e o da fonte" do
    problems = problems_of { |pdf| pdf.font("Times-Bold") { pdf.text("corpo") } }

    expect(problems).to eq(["teste.pdf: fonte fora do arquivo: Times-Bold"])
  end

  it "acusa o PDF sem fonte nenhuma" do
    expect(PdfEmbeddedFonts.problem_in(Prawn::Document.new.render)).to eq("nenhuma fonte")
  end

  # A conferencia so ve o que passa por PdfHelper#new_document.
  it "alcanca todo PDF do sistema" do
    templates = Dir[Rails.root.join("app/**/*.prawn")]
    sources = Dir[Rails.root.join("{app,lib}/**/*.{rb,rake,prawn,erb}")]
    generators = sources.select { |path| File.read(path).match?(/\bprawn_document\b|^[^#\n]*Prawn::Document\.(new|generate)/) }

    expect(templates).not_to be_empty
    expect(templates.reject { |path| File.read(path).match?(/^new_document\(/) }).to be_empty
    expect(generators).to eq([Rails.root.join("app/helpers/pdf_helper.rb").to_s])
  end
end
