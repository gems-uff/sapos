# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A consulta "Bolsas não alocadas" do seed alimenta o e-mail "Bolsas
# disponíveis". Ela lista as bolsas válidas que não têm alocação em vigor na data
# de consulta nem alocação cadastrada para começar em mês posterior: essa bolsa já
# está prometida, e o e-mail diz o que se pode alocar agora. A alocação está em vigor do mês de início ao mês do seu fim,
# inclusive, e o fim é a Data de Encerramento, se houver, ou a data limite: a
# mesma regra de ScholarshipDuration#active?.
#
# Continua na lista, com aviso próprio, a bolsa que está em vigor para aluno
# desligado em mês anterior: o desligamento é recusado quando a bolsa vai além do
# mês dele, mas nenhuma validação impede estender a alocação depois.
#
# A suíte não carrega os seeds. O spec lê a consulta no arquivo, grava-a como o
# seed grava e a executa por Query#execute e por Notification#execute.
RSpec.describe "Consulta do seed: Bolsas não alocadas" do
  include_context "consulta somente-leitura na conexao do teste"

  # O item da lista `queries` do seed, com os parâmetros e a notificação.
  def consulta_do_seed
    seed = Rails.root.join("db/seeds/02.reports_notifications.rb").read
    item = seed[/^  (\{ name: "Bolsas não alocadas",\n.*?^  \}),$/m, 1]
    raise "a consulta não está mais no seed com este nome" if item.nil?
    eval(item) # rubocop:disable Security/Eval
  end

  before(:each) do
    dados = consulta_do_seed
    @consulta = Query.new(dados.except(:params, :notifications))
    dados[:params].each { |param| @consulta.params.build(param) }
    @consulta.save!
    @notificacao = Notification.create!(dados[:notifications].first.merge(query: @consulta))

    @nivel = FactoryBot.create(:level)
    @bolsa = criar_bolsa("B-1")
  end

  def criar_bolsa(numero, inicio: Date.new(2026, 1, 1), fim: Date.new(2027, 12, 1))
    FactoryBot.create(:scholarship, scholarship_number: numero, level: @nivel, start_date: inicio, end_date: fim)
  end

  # Alocação de janeiro a junho de 2026, a menos que se diga outra coisa.
  def alocar(inicio: Date.new(2026, 1, 1), limite: Date.new(2026, 6, 1), encerramento: nil)
    matricula = FactoryBot.create(:enrollment, level: @nivel, admission_date: Date.new(2026, 1, 1))
    FactoryBot.create(:scholarship_duration, scholarship: @bolsa, enrollment: matricula,
      start_date: inicio, end_date: limite, cancel_date: encerramento)
  end

  def desligar(alocacao, data)
    FactoryBot.create(:dismissal, enrollment: alocacao.enrollment, date: data)
  end

  # As linhas da consulta em +data+, cada uma como { coluna => valor em texto }.
  def linhas(data)
    resultado = @consulta.execute(data_consulta: data.to_s)
    resultado[:rows].map { |linha| resultado[:columns].zip(linha.map { |valor| valor&.to_s }).to_h }
  end

  def listadas(data)
    linhas(data).pluck("scholarship_number")
  end

  describe "a bolsa nunca alocada" do
    it "é listada, com as quatro colunas (controle)" do
      expect(linhas(Date.new(2026, 5, 15))).to eq([{
        "scholarship_number" => "B-1", "data_termino" => "não alocada",
        "validade_da_bolsa" => "2027-12-31", "validade_alocacao" => "não alocada"
      }])
    end

    it "é listada quando não tem fim de validade (controle)" do
      @bolsa.update!(end_date: nil)
      expect(listadas(Date.new(2026, 5, 15))).to eq(["B-1"])
    end

    it "não é listada depois do mês em que a validade acaba (controle)" do
      @bolsa.update!(end_date: Date.new(2026, 4, 1))
      expect(listadas(Date.new(2026, 5, 1))).to eq([])
    end

    it "é listada até o último dia do mês em que a validade acaba" do
      @bolsa.update!(end_date: Date.new(2026, 4, 1))
      expect(listadas(Date.new(2026, 4, 30))).to eq(["B-1"])
    end

    it "só é listada a partir do mês em que a validade começa" do
      @bolsa.update!(start_date: Date.new(2026, 6, 1))
      expect(listadas(Date.new(2026, 5, 31))).to eq([])
      expect(listadas(Date.new(2026, 6, 1))).to eq(["B-1"])
    end
  end

  describe "a alocação que termina no prazo, sem encerramento" do
    before(:each) { @alocacao = alocar }

    it "ocupa a bolsa até o último dia do mês da data limite (controle)" do
      expect(listadas(Date.new(2026, 1, 1))).to eq([])
      expect(listadas(Date.new(2026, 5, 15))).to eq([])
      expect(listadas(Date.new(2026, 6, 30))).to eq([])
    end

    it "libera a bolsa no mês seguinte (controle)" do
      expect(listadas(Date.new(2026, 7, 1))).to eq(["B-1"])
    end

    it "diz quando a alocação terminou" do
      expect(linhas(Date.new(2026, 7, 1))).to eq([{
        "scholarship_number" => "B-1", "data_termino" => "2026-06-30",
        "validade_da_bolsa" => "2027-12-31", "validade_alocacao" => "2026-06-30"
      }])
    end

    it "não deixa a bolsa na lista depois de realocada" do
      alocar(inicio: Date.new(2026, 7, 1), limite: Date.new(2026, 12, 1))
      expect(listadas(Date.new(2026, 7, 1))).to eq([])
      expect(listadas(Date.new(2026, 8, 15))).to eq([])
    end

    it "não repete a bolsa quando a realocação também termina, e mostra a última" do
      alocar(inicio: Date.new(2026, 7, 1), limite: Date.new(2026, 12, 1), encerramento: Date.new(2026, 9, 1))
      expect(linhas(Date.new(2026, 10, 1)).map { |linha| linha.values_at("data_termino", "validade_alocacao") })
        .to eq([["2026-09-30", "2026-12-31"]])
    end
  end

  describe "a alocação encerrada em abril, antes da data limite" do
    before(:each) { alocar(encerramento: Date.new(2026, 4, 1)) }

    it "ocupa a bolsa até o último dia do mês do encerramento" do
      expect(listadas(Date.new(2026, 3, 15))).to eq([])
      expect(listadas(Date.new(2026, 4, 30))).to eq([])
    end

    it "libera a bolsa no mês seguinte (controle)" do
      expect(listadas(Date.new(2026, 5, 1))).to eq(["B-1"])
    end

    it "não deixa a bolsa na lista depois de realocada (controle)" do
      alocar(inicio: Date.new(2026, 5, 1), limite: Date.new(2026, 12, 1))
      expect(listadas(Date.new(2026, 5, 15))).to eq([])
    end
  end

  describe "a alocação que só começa em mês posterior ao da consulta" do
    it "tira a bolsa da lista desde já, ocupa-a quando começa e a libera quando termina" do
      alocar(inicio: Date.new(2026, 4, 1))
      expect(listadas(Date.new(2026, 1, 1))).to eq([])
      expect(listadas(Date.new(2026, 3, 31))).to eq([])
      expect(listadas(Date.new(2026, 4, 1))).to eq([])
      expect(listadas(Date.new(2026, 7, 1))).to eq(["B-1"])
    end

    it "tira da lista a bolsa cuja alocação anterior terminou sem encerramento" do
      alocar
      expect(listadas(Date.new(2026, 7, 15))).to eq(["B-1"])

      alocar(inicio: Date.new(2026, 9, 1), limite: Date.new(2026, 12, 1))
      expect(listadas(Date.new(2026, 7, 15))).to eq([])
      expect(listadas(Date.new(2026, 8, 31))).to eq([])
      expect(listadas(Date.new(2026, 9, 1))).to eq([])
    end

    it "tira da lista a bolsa em vigor para aluno desligado" do
      desligada = alocar
      desligar(desligada, Date.new(2026, 6, 1))
      desligada.reload.update!(end_date: Date.new(2026, 8, 1))
      expect(linhas(Date.new(2026, 7, 15)).pluck("data_termino")).to eq(["alocada a aluno desligado"])

      alocar(inicio: Date.new(2026, 9, 1), limite: Date.new(2026, 12, 1))
      expect(listadas(Date.new(2026, 7, 15))).to eq([])
      expect(listadas(Date.new(2026, 9, 1))).to eq([])
    end

    it "tira a bolsa da lista mesmo que o aluno já esteja desligado, e a aponta quando a alocação começa" do
      desligada = alocar
      desligar(desligada, Date.new(2026, 6, 1))
      desligada.reload.update!(start_date: Date.new(2026, 9, 1), end_date: Date.new(2026, 12, 1))

      expect(listadas(Date.new(2026, 8, 31))).to eq([])
      expect(linhas(Date.new(2026, 9, 1)).pluck("data_termino")).to eq(["alocada a aluno desligado"])
    end
  end

  describe "o aluno desligado no último mês da alocação, sem encerramento" do
    before(:each) { desligar(alocar, Date.new(2026, 6, 1)) }

    it "ocupa a bolsa até o fim desse mês" do
      expect(listadas(Date.new(2026, 5, 15))).to eq([])
      expect(listadas(Date.new(2026, 6, 15))).to eq([])
    end

    it "libera a bolsa no mês seguinte, como qualquer alocação terminada" do
      expect(linhas(Date.new(2026, 7, 1)).pluck("scholarship_number", "data_termino"))
        .to eq([["B-1", "2026-06-30"]])
    end

    it "não deixa a bolsa na lista depois de realocada" do
      alocar(inicio: Date.new(2026, 7, 1), limite: Date.new(2026, 12, 1))
      expect(listadas(Date.new(2026, 7, 15))).to eq([])
    end

    it "não traz de volta a bolsa cuja validade acabou" do
      @bolsa.update!(end_date: Date.new(2026, 6, 1))
      expect(listadas(Date.new(2026, 7, 15))).to eq([])
    end
  end

  describe "a alocação em vigor de aluno desligado em mês anterior" do
    before(:each) do
      alocacao = alocar
      desligar(alocacao, Date.new(2026, 6, 1))
      alocacao.reload.update!(end_date: Date.new(2026, 12, 1))
    end

    it "é apontada a partir do mês seguinte ao desligamento (controle)" do
      expect(linhas(Date.new(2026, 7, 1))).to eq([{
        "scholarship_number" => "B-1", "data_termino" => "alocada a aluno desligado",
        "validade_da_bolsa" => "2027-12-31", "validade_alocacao" => "2026-12-31"
      }])
    end

    it "não é apontada no mês do desligamento nem antes" do
      expect(listadas(Date.new(2026, 5, 15))).to eq([])
      expect(listadas(Date.new(2026, 6, 30))).to eq([])
    end

    it "é apontada até o último dia do último mês da alocação" do
      [Date.new(2026, 12, 1), Date.new(2026, 12, 31)].each do |data|
        expect(linhas(data).pluck("scholarship_number", "data_termino"))
          .to eq([["B-1", "alocada a aluno desligado"]])
      end
    end

    it "deixa de ser apontada como de aluno desligado depois que termina" do
      expect(linhas(Date.new(2027, 1, 1)).pluck("scholarship_number", "data_termino"))
        .to eq([["B-1", "2026-12-31"]])
    end
  end

  # As validações da tela não deixam duas alocações se sobreporem nem o fim cair
  # no meio do mês; o registro antigo ou importado pode ter os dois.
  describe "o registro que não passou pelas validações da tela" do
    it "ocupa a bolsa quando há outra alocação em vigor, além da do aluno desligado" do
      desligada = alocar(limite: Date.new(2026, 4, 1))
      desligar(desligada, Date.new(2026, 4, 1))
      alocar(inicio: Date.new(2026, 5, 1), limite: Date.new(2026, 8, 1))
      desligada.update_columns(end_date: Date.new(2026, 12, 31))

      expect(listadas(Date.new(2026, 6, 15))).to eq([])
      expect(linhas(Date.new(2026, 9, 1)).pluck("data_termino")).to eq(["alocada a aluno desligado"])
    end

    it "ocupa a bolsa o mês inteiro quando a data limite é o dia 1" do
      alocar.update_columns(end_date: Date.new(2026, 6, 1))
      expect(listadas(Date.new(2026, 6, 15))).to eq([])
      expect(listadas(Date.new(2026, 7, 1))).to eq(["B-1"])
    end
  end

  # A tela mostra como disponível a bolsa livre no mês, mesmo com alocação futura.
  # Aqui, B-1 em julho: livre entre as duas alocações, e a segunda já cadastrada.
  it "concorda, mês a mês, com a busca por bolsa disponível da tela de bolsas, salvo a de alocação futura" do
    alocar
    alocar(inicio: Date.new(2026, 8, 1), limite: Date.new(2026, 12, 1), encerramento: Date.new(2026, 10, 1))
    criar_bolsa("B-2", inicio: Date.new(2026, 3, 1), fim: Date.new(2026, 9, 1))

    (1..12).each do |mes|
      valor = { use: "yes", month: mes.to_s, year: "2026" }
      na_tela = Scholarship.where(*ScholarshipsController.condition_for_available_column(nil, valor, nil))
      dia_1 = Date.new(2026, mes, 1)
      disponiveis = na_tela.order(:scholarship_number).pluck(:scholarship_number)
      expect(disponiveis).to include("B-1") if mes == 7
      esperadas = mes == 7 ? disponiveis - ["B-1"] : disponiveis
      [dia_1, dia_1.end_of_month].each do |data|
        expect([data, listadas(data)]).to eq([data, esperadas])
      end
    end
  end

  it "põe no e-mail a bolsa livre, e não a realocada" do
    alocar
    alocar(inicio: Date.new(2026, 7, 1), limite: Date.new(2026, 12, 1))
    criar_bolsa("B-2")

    aviso = @notificacao.execute(
      skip_update: true, override_params: { data_consulta: "02/08/2026" }
    )[:notifications].first

    expect(aviso[:subject]).to eq("Bolsas disponíveis")
    expect(aviso[:body]).to include("- B-2")
    expect(aviso[:body]).not_to include("B-1")
  end
end
