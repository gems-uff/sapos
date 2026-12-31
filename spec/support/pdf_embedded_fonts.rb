# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Recusa o PDF que cita fonte sem levá-la dentro do arquivo. As fontes padrão do
# PDF (Helvetica, Times, Courier) dependem do leitor de quem abre, e o caractere
# que elas não têm impede o documento de sair.
#
# Todo PDF do SAPOS sai de PdfHelper#new_document, então a conferência é ali:
# vale para cada documento que a suíte gera, em spec de qualquer tipo. O exemplo
# falha no fim, e não na geração, porque a exceção levantada dentro da
# requisição viraria um 500 sem explicação.
module PdfEmbeddedFonts
  extend self

  def problems
    @problems ||= []
  end

  # As fontes citadas que não vão no arquivo. O PDF sem fonte nenhuma também é
  # recusado: todo documento tem cabeçalho, então a leitura é que falhou.
  def problem_in(content)
    fonts = fonts_of(content)
    return "nenhuma fonte" if fonts.empty?

    missing = fonts.reject { |_, embedded| embedded }.map(&:first).uniq.sort
    "fonte fora do arquivo: #{missing.join(", ")}" if missing.any?
  end

  # [nome da fonte, vai dentro do arquivo?] de cada fonte citada.
  def fonts_of(content)
    objects = PDF::Reader::ObjectHash.new(StringIO.new(content))
    # A Type0 só aponta para a fonte de verdade, que é outro objeto.
    fonts = objects.values.select { |object| object.is_a?(Hash) && object[:Type] == :Font && object[:Subtype] != :Type0 }
    fonts.map do |font|
      descriptor = objects.deref(font[:FontDescriptor]) || {}
      [font[:BaseFont].to_s, %i[FontFile FontFile2 FontFile3].any? { |key| descriptor.key?(key) }]
    end
  end

  module Check
    def new_document(name, ...)
      super.tap do |document|
        problem = PdfEmbeddedFonts.problem_in(document)
        PdfEmbeddedFonts.problems << "#{name}: #{problem}" if problem
      end
    end
  end
end

PdfHelper.prepend(PdfEmbeddedFonts::Check)

RSpec.configure do |config|
  config.after(:each) do
    problems = PdfEmbeddedFonts.problems.slice!(0..)
    expect(problems).to be_empty, "PDF recusado (spec/support/pdf_embedded_fonts.rb): #{problems.join("; ")}"
  end
end
