# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O aluno não tem duas bolsas no mesmo período, e a bolsa não fica com dois
# alunos no mesmo período. A alocação existente vai de abril a junho; cada
# exemplo põe a nova numa posição em relação a ela. O último mês é o do
# encerramento, quando há, ou o da data limite de concessão, e conta inteiro
# como ocupado. As datas da alocação nova são as que a tela envia, no dia 1: o
# último dia do mês só entra ao gravar.
RSpec.describe ScholarshipDuration, "sobreposição de alocações", type: :model do
  before(:each) do
    @level = FactoryBot.create(:level)
    @aluno = FactoryBot.create(:enrollment, level: @level)
    @bolsa = criar_bolsa
  end

  def criar_bolsa
    FactoryBot.create(:scholarship, level: @level,
      start_date: Date.new(2025, 1, 1), end_date: Date.new(2027, 12, 31))
  end

  def mes(numero)
    Date.new(2026, numero, 1)
  end

  def alocar(inicio, fim, encerramento: nil)
    ScholarshipDuration.create!(scholarship: @bolsa, enrollment: @aluno,
      start_date: inicio, end_date: fim, cancel_date: encerramento)
  end

  # Os erros da alocação nova: o campo e o código da mensagem. O validador de
  # unicidade guarda como tipo sempre :taken, e o código próprio em `message`.
  def erros(inicio, fim, encerramento: nil)
    alocacao = ScholarshipDuration.new(scholarship: @nova_bolsa, enrollment: @novo_aluno,
      start_date: inicio, end_date: fim, cancel_date: encerramento)
    alocacao.valid?
    alocacao.errors.map { |erro| [erro.attribute, erro.options[:message] || erro.type] }
  end

  # Com data em branco há também o erro da obrigatoriedade; aqui só interessa o
  # da sobreposição. A falta da data tem de estar entre os erros.
  def sobreposicao(inicio, fim, encerramento: nil)
    todos = erros(inicio, fim, encerramento: encerramento)
    expect(todos).to include([inicio.nil? ? :start_date : :end_date, :blank])
    todos & [
      [:enrollment, :enrollment_and_scholarship_uniqueness],
      [:start_date, :start_date_before_scholarship_end_date],
      [:start_date, :start_date_before_scholarship_cancel_date],
      [:end_date, :scholarship_start_date_after_end_or_cancel_date],
      [:cancel_date, :scholarship_start_date_after_end_or_cancel_date]
    ]
  end

  describe "aluno que já tem outra bolsa" do
    before(:each) do
      @novo_aluno = @aluno
      @nova_bolsa = criar_bolsa
    end

    let(:recusa) { [[:enrollment, :enrollment_and_scholarship_uniqueness]] }

    context "com a existente de abril a junho" do
      before(:each) { @existente = alocar(mes(4), mes(6)) }

      it "aceita a que termina no mês anterior ao começo da existente" do
        expect(erros(mes(1), mes(3))).to be_empty
      end

      it "recusa a que termina no mês em que a existente começa" do
        expect(erros(mes(1), mes(4))).to eq(recusa)
      end

      it "recusa a que começa antes e termina dentro da existente" do
        expect(erros(mes(2), mes(5))).to eq(recusa)
      end

      it "recusa a de mesmo período" do
        expect(erros(mes(4), mes(6))).to eq(recusa)
      end

      it "recusa a contida na existente" do
        expect(erros(mes(5), mes(5))).to eq(recusa)
      end

      it "recusa a que contém a existente" do
        expect(erros(mes(3), mes(7))).to eq(recusa)
      end

      it "recusa a que começa no último dia da existente" do
        expect(erros(Date.new(2026, 6, 30), mes(8))).to eq(recusa)
      end

      it "aceita a que começa no mês seguinte ao fim da existente" do
        expect(erros(mes(7), mes(8))).to be_empty
      end

      it "aceita a encerrada no mês anterior ao começo da existente" do
        expect(erros(mes(1), mes(12), encerramento: mes(3))).to be_empty
      end

      it "recusa a encerrada no mês em que a existente começa" do
        expect(erros(mes(1), mes(12), encerramento: mes(4))).to eq(recusa)
      end

      it "recusa a encerrada depois de a existente começar" do
        expect(erros(mes(1), mes(12), encerramento: mes(5))).to eq(recusa)
      end

      it "aceita outro aluno, com outra bolsa, no mesmo período" do
        @novo_aluno = FactoryBot.create(:enrollment, level: @level)

        expect(erros(mes(4), mes(6))).to be_empty
      end

      it "não confunde a bolsa de outro aluno no período com a que o aluno já encerrou" do
        @novo_aluno = FactoryBot.create(:enrollment, level: @level)
        ScholarshipDuration.create!(scholarship: criar_bolsa, enrollment: @novo_aluno,
          start_date: mes(1), end_date: mes(2))

        expect(erros(mes(4), mes(6))).to be_empty
      end

      it "não acusa o aluno enquanto a bolsa não foi escolhida" do
        @nova_bolsa = nil

        expect(erros(mes(4), mes(6)).map(&:first).uniq).to eq([:scholarship])
      end

      it "aceita editar uma das alocações do aluno, que não sobrepõe a si mesma" do
        alocar(mes(10), mes(12))
        @existente.end_date = mes(8)

        expect(@existente).to be_valid
      end

      # Falta a data: quem a cobra é a obrigatoriedade, e o conflito só aparece
      # quando as datas preenchidas bastam para prová-lo.
      it "não acusa sobreposição sem a data de início" do
        expect(sobreposicao(nil, mes(8))).to be_empty
        expect(sobreposicao(nil, mes(8), encerramento: mes(5))).to be_empty
      end

      it "não acusa sobreposição sem a data limite, com início anterior ao da existente" do
        expect(sobreposicao(mes(1), nil)).to be_empty
        expect(sobreposicao(mes(1), nil, encerramento: mes(3))).to be_empty
      end

      it "acusa, mesmo sem a data limite, a sobreposição que o início ou o encerramento provam" do
        expect(sobreposicao(mes(5), nil)).to eq(recusa)
        expect(sobreposicao(mes(1), nil, encerramento: mes(5))).to eq(recusa)
      end
    end

    context "com a existente de abril a junho, encerrada em maio" do
      before(:each) { alocar(mes(4), mes(6), encerramento: mes(5)) }

      it "recusa a que começa no último dia do mês do encerramento" do
        expect(erros(Date.new(2026, 5, 31), mes(8))).to eq(recusa)
      end

      it "aceita a que começa no mês seguinte ao encerramento" do
        expect(erros(mes(6), mes(8))).to be_empty
      end
    end

    describe "com duas existentes" do
      # Sem a data limite, a futura não se compara, e a conferência segue para a
      # próxima: a nova começa dentro da de abril a junho.
      it "recusa, sem a data limite, pela mais antiga cadastrada depois da futura" do
        alocar(mes(8), mes(9))
        alocar(mes(4), mes(6))

        expect(sobreposicao(mes(5), nil)).to eq(recusa)
      end
    end
  end

  describe "bolsa que já está com outro aluno" do
    before(:each) do
      @novo_aluno = FactoryBot.create(:enrollment, level: @level)
      @nova_bolsa = @bolsa
    end

    let(:comeca_antes_do_fim) { [[:start_date, :start_date_before_scholarship_end_date]] }
    let(:comeca_antes_do_encerramento) { [[:start_date, :start_date_before_scholarship_cancel_date]] }
    let(:termina_depois_do_comeco) { [[:end_date, :scholarship_start_date_after_end_or_cancel_date]] }
    let(:encerra_depois_do_comeco) { [[:cancel_date, :scholarship_start_date_after_end_or_cancel_date]] }

    context "com a existente de abril a junho" do
      before(:each) { @existente = alocar(mes(4), mes(6)) }

      it "aceita a que termina no mês anterior ao começo da existente" do
        expect(erros(mes(1), mes(3))).to be_empty
      end

      it "recusa, pela data limite, a que termina no mês em que a existente começa" do
        expect(erros(mes(1), mes(4))).to eq(termina_depois_do_comeco)
      end

      it "recusa, pela data limite, a que começa antes e termina dentro da existente" do
        expect(erros(mes(2), mes(5))).to eq(termina_depois_do_comeco)
      end

      it "recusa, pela data de início, a de mesmo período" do
        expect(erros(mes(4), mes(6))).to eq(comeca_antes_do_fim)
      end

      it "recusa, pela data de início, a contida na existente" do
        expect(erros(mes(5), mes(5))).to eq(comeca_antes_do_fim)
      end

      it "recusa, pela data limite, a que contém a existente" do
        expect(erros(mes(3), mes(7))).to eq(termina_depois_do_comeco)
      end

      it "recusa, pela data de início, a que começa no último dia da existente" do
        expect(erros(Date.new(2026, 6, 30), mes(8))).to eq(comeca_antes_do_fim)
      end

      it "aceita a que começa no mês seguinte ao fim da existente" do
        expect(erros(mes(7), mes(8))).to be_empty
      end

      it "aceita a encerrada no mês anterior ao começo da existente" do
        expect(erros(mes(1), mes(12), encerramento: mes(3))).to be_empty
      end

      it "recusa, pelo encerramento, a encerrada no mês em que a existente começa" do
        expect(erros(mes(1), mes(12), encerramento: mes(4))).to eq(encerra_depois_do_comeco)
      end

      it "recusa, pelo encerramento, a encerrada depois de a existente começar" do
        expect(erros(mes(1), mes(12), encerramento: mes(5))).to eq(encerra_depois_do_comeco)
      end

      it "aceita editar a existente, que não sobrepõe a si mesma" do
        @existente.end_date = mes(8)

        expect(@existente).to be_valid
      end

      # Falta a data: quem a cobra é a obrigatoriedade, e o conflito só aparece
      # quando as datas preenchidas bastam para prová-lo.
      it "não acusa sobreposição sem a data de início" do
        expect(sobreposicao(nil, mes(8))).to be_empty
        expect(sobreposicao(nil, mes(8), encerramento: mes(5))).to be_empty
      end

      it "não acusa sobreposição sem a data limite, com início anterior ao da existente" do
        expect(sobreposicao(mes(1), nil)).to be_empty
        expect(sobreposicao(mes(1), nil, encerramento: mes(3))).to be_empty
      end

      it "acusa, mesmo sem a data limite, a sobreposição que o início ou o encerramento provam" do
        expect(sobreposicao(mes(5), nil)).to eq(comeca_antes_do_fim)
        expect(sobreposicao(mes(1), nil, encerramento: mes(5))).to eq(encerra_depois_do_comeco)
      end
    end

    context "com a existente de abril a junho, encerrada em maio" do
      before(:each) { alocar(mes(4), mes(6), encerramento: mes(5)) }

      it "recusa, pela data de início, a que começa no último dia do mês do encerramento" do
        expect(erros(Date.new(2026, 5, 31), mes(8))).to eq(comeca_antes_do_encerramento)
      end

      it "aceita a que começa no mês seguinte ao encerramento" do
        expect(erros(mes(6), mes(8))).to be_empty
      end
    end

    # O formulário mostra um conflito por vez, mesmo quando a alocação nova
    # sobrepõe duas existentes, e qualquer que seja a primeira cadastrada. A
    # nova começa dentro da existente de abril a junho e passa do começo da de
    # agosto a setembro.
    describe "com duas existentes" do
      it "acusa um conflito só quando a mais antiga foi cadastrada antes" do
        alocar(mes(4), mes(6))
        alocar(mes(8), mes(9))

        expect(erros(mes(5), mes(12)).size).to eq(1)
      end

      it "acusa um conflito só quando a mais antiga, encerrada, foi cadastrada antes" do
        alocar(mes(4), mes(6), encerramento: mes(5))
        alocar(mes(8), mes(9))

        expect(erros(mes(5), mes(12)).size).to eq(1)
      end

      it "acusa um conflito só quando a mais antiga foi cadastrada depois" do
        alocar(mes(8), mes(9))
        alocar(mes(4), mes(6))

        expect(erros(mes(5), mes(12)).size).to eq(1)
      end

      it "acusa um conflito só quando a mais antiga foi cadastrada depois e a nova tem encerramento" do
        alocar(mes(8), mes(9))
        alocar(mes(4), mes(6))

        expect(erros(mes(5), mes(12), encerramento: mes(11)).size).to eq(1)
      end

      # Sem a data limite, a futura não se compara, e a conferência segue para a
      # próxima: a nova começa dentro da de abril a junho.
      it "recusa, sem a data limite, pela mais antiga cadastrada depois da futura" do
        alocar(mes(8), mes(9))
        alocar(mes(4), mes(6))

        expect(sobreposicao(mes(5), nil)).to eq(comeca_antes_do_fim)
      end
    end
  end
end
