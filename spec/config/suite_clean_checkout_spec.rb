# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Conferencia de arquivo novo no checkout" do
  around(:each) do |exemplo|
    Dir.mktmpdir do |raiz|
      @raiz = raiz
      FileUtils.mkdir_p(File.join(raiz, "tmp"))
      FileUtils.touch(File.join(raiz, "tmp/antigo.txt"))
      @antes = CleanCheckout.entradas(raiz)
      exemplo.run
    end
  end

  def cria(caminho)
    FileUtils.mkdir_p(File.dirname(File.join(@raiz, caminho)))
    FileUtils.touch(File.join(@raiz, caminho))
  end

  it "acusa o arquivo novo na raiz, em tmp/ e em uploads/tmp" do
    cria("solto.txt")
    cria("tmp/anexo.pdf")
    cria("uploads/tmp/entrada")

    expect(CleanCheckout.novas(@antes, @raiz))
      .to eq(["solto.txt", "tmp/anexo.pdf", "uploads", "uploads/tmp", "uploads/tmp/entrada"])
  end

  it "aceita o que a propria rodada cria e o que ja estava la" do
    cria("coverage/index.html")
    cria("tmp/test_downloads2/relatorio.pdf")

    expect(CleanCheckout.novas(@antes, @raiz)).to be_empty
  end
end
