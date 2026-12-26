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

    it "recusa a parte que o baseline não tem, em vez de gravá-la" do
      expect { expect_matches_golden_lines("parte", "d | 4\n", order: ordem) }.to recusa
      expect(arquivo.read).to eq("a | 1\nb | 2\nc | 3\n")
    end

    it "recusa quando o arquivo não existe, sem criá-lo" do
      arquivo.delete

      expect { expect_matches_golden_lines("parte", "b | 2\n", order: ordem) }.to recusa
      expect(arquivo).not_to exist
    end

    it "sem linha a conferir, aceita e não regrava o arquivo" do
      expect { expect_matches_golden_lines("parte", "", order: %w[a b]) }.not_to raise_error
      expect(arquivo.read).to eq("a | 1\nb | 2\nc | 3\n")
    end
  end

  context "com GOLDEN=overwrite" do
    before(:each) { com_golden("overwrite") }

    it "põe no lugar da ordem a parte que o baseline ainda não tem" do
      arquivo.write("a | 1\nb | 2\nc | 3\n")

      expect_matches_golden_lines("parte", "d | 4\n", order: %w[d a b c])

      expect(arquivo.read).to eq("d | 4\na | 1\nb | 2\nc | 3\n")
    end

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

# O baseline em blocos (GoldenMaster#expect_matches_golden_blocks): cada
# exemplo responde por todos os blocos de uma chave, e a parte que falta no
# arquivo é divergência, não baseline a gravar.
RSpec.describe "Baseline conferido por blocos" do
  include GoldenMaster

  let(:ordem) { %w[a b c d] }
  let(:arquivo) { GoldenMaster::GOLDEN_DIR.join("parte.txt") }
  let(:gravado) { "== a | um\n  x: 1\n== a | dois\n  x: 2\n== b | um\n  x: 3\n" }

  before(:each) do
    @pasta = Dir.mktmpdir
    stub_const("GoldenMaster::GOLDEN_DIR", Pathname.new(@pasta))
    arquivo.write(gravado)
  end
  after(:each) { FileUtils.remove_entry(@pasta) }

  def com_golden(valor)
    allow(ENV).to receive(:[]).and_call_original
    allow(ENV).to receive(:[]).with("GOLDEN").and_return(valor)
  end

  def conferir(chave, conteudo)
    expect_matches_golden_blocks("parte", conteudo, key: chave, order: ordem)
  end

  def recusa
    raise_error(RSpec::Expectations::ExpectationNotMetError, /divergiu do baseline/)
  end

  context "ao conferir" do
    before(:each) { com_golden(nil) }
    after(:each) { expect(arquivo.read).to eq(gravado) if arquivo.exist? }

    it "aceita os blocos iguais aos da chave, sem olhar os das outras" do
      expect { conferir("a", "== a | um\n  x: 1\n== a | dois\n  x: 2\n") }.not_to raise_error
      expect { conferir("b", "== b | um\n  x: 3\n") }.not_to raise_error
    end

    it "recusa o bloco que mudou" do
      expect { conferir("b", "== b | um\n  x: 9\n") }.to recusa
    end

    it "recusa o bloco que só um dos lados tem" do
      expect { conferir("a", "== a | um\n  x: 1\n") }.to recusa
      expect { conferir("b", "== b | um\n  x: 3\n== b | dois\n  x: 4\n") }.to recusa
    end

    it "recusa a chave que o baseline não tem, em vez de gravá-la" do
      expect { conferir("c", "== c | um\n  x: 5\n") }.to recusa
    end

    it "sem bloco, aceita a chave ausente do baseline e recusa a presente" do
      expect { conferir("c", "") }.not_to raise_error
      expect { conferir("b", "") }.to recusa
    end

    it "recusa quando o arquivo não existe" do
      arquivo.delete
      expect { conferir("b", "== b | um\n  x: 3\n") }.to recusa
    end
  end

  context "com GOLDEN=overwrite" do
    before(:each) { com_golden("overwrite") }

    it "troca os blocos da chave, mantém os das outras e tira o que saiu da ordem" do
      arquivo.write("#{gravado}== z | um\n  x: 0\n")

      conferir("a", "== a | um\n  x: 9\n")

      expect(arquivo.read).to eq("== a | um\n  x: 9\n== b | um\n  x: 3\n")
    end

    it "tira do arquivo a chave que ficou sem bloco" do
      conferir("a", "")

      expect(arquivo.read).to eq("== b | um\n  x: 3\n")
    end

    it "cria o arquivo que não existe" do
      arquivo.delete

      conferir("c", "== c | um\n  x: 5\n")

      expect(arquivo.read).to eq("== c | um\n  x: 5\n")
    end
  end
end
