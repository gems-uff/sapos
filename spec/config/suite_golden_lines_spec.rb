# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O baseline em que cada exemplo responde por parte das linhas
# (GoldenMaster#expect_matches_golden_lines): quem confere uma parte não pode
# aprovar a parte errada, nem estragar a dos outros ao regravar.
RSpec.describe "Baseline conferido por linhas" do
  include GoldenMaster

  let(:ordem) { %w[a b c d] }
  let(:arquivo) { GoldenMaster::GOLDEN_DIR.join("parte.txt") }

  before(:each) do
    @pasta = Dir.mktmpdir
    stub_const("GoldenMaster::GOLDEN_DIR", Pathname.new(@pasta))
  end
  after(:each) { FileUtils.remove_entry(@pasta) }

  def com_golden(valor)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("GOLDEN").and_return(valor)
  end

  def recusa
    raise_error(RSpec::Expectations::ExpectationNotMetError, /divergiu do baseline/)
  end

  context "com o baseline gravado" do
    before(:each) do
      com_golden(nil)
      arquivo.write("a | 1\nb | 2\nc | 3\n")
    end

    it "aceita as linhas iguais às de mesma chave, sem olhar as outras" do
      expect { expect_matches_golden_lines("parte", "b | 2\n", order: ordem) }.not_to raise_error
      expect { expect_matches_golden_lines("parte", "a | 1\nc | 3\n", order: ordem) }.not_to raise_error
    end

    it "recusa a linha que mudou" do
      expect { expect_matches_golden_lines("parte", "b | 9\n", order: ordem) }.to recusa
    end

    it "recusa a linha que o baseline não tem, ao lado de uma que ele tem" do
      expect { expect_matches_golden_lines("parte", "c | 3\nd | 4\n", order: ordem) }.to recusa
    end

    it "não regrava o arquivo ao conferir" do
      expect { expect_matches_golden_lines("parte", "b | 9\n", order: ordem) }.to recusa
      expect(arquivo.read).to eq("a | 1\nb | 2\nc | 3\n")
    end

    it "grava no lugar a parte que o baseline ainda não tem, e pede nova rodada" do
      # O skip de verdade marcaria este exemplo como pulado.
      expect(self).to receive(:skip).with(/baseline parte gravado/)

      expect_matches_golden_lines("parte", "d | 4\n", order: %w[d a b c])

      expect(arquivo.read).to eq("d | 4\na | 1\nb | 2\nc | 3\n")
    end
  end

  context "com GOLDEN=overwrite" do
    before(:each) { com_golden("overwrite") }

    it "troca as linhas da parte, mantém as dos outros e tira a que saiu da ordem" do
      arquivo.write("a | 1\nb | 2\nc | 3\nz | 0\n")

      expect_matches_golden_lines("parte", "b | 9\nd | 4\n", order: ordem)

      expect(arquivo.read).to eq("a | 1\nb | 9\nc | 3\nd | 4\n")
    end

    it "cria o arquivo que não existe" do
      expect_matches_golden_lines("parte", "b | 2\n", order: ordem)

      expect(arquivo.read).to eq("b | 2\n")
    end
  end
end
