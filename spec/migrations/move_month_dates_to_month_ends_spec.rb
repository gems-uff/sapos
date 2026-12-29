# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261228120000_move_month_dates_to_month_ends.rb")

# A migration roda uma vez, na atualização, sobre o que cada instalação gravou.
# As linhas entram aqui em SQL, com o dia que o modelo já não deixa gravar, e são
# lidas também em SQL: o que se confere é o que ficou no banco.
RSpec.describe MoveMonthDatesToMonthEnds do
  let(:conexao) { ActiveRecord::Base.connection }
  let(:gravado_em) { "2015-06-07 08:09:10" }

  def inserir(tabela, colunas)
    colunas = colunas.merge(created_at: gravado_em, updated_at: gravado_em)
    nomes = colunas.keys.map { |nome| conexao.quote_column_name(nome) }.join(", ")
    valores = colunas.values.map { |valor| conexao.quote(valor) }.join(", ")
    conexao.insert("INSERT INTO #{tabela} (#{nomes}) VALUES (#{valores})")
  end

  def desligamento(data)
    inserir("dismissals", date: data, obs: "obs")
  end

  def matricula(data)
    inserir("enrollments", admission_date: data, enrollment_number: "M-#{data || "sem-data"}")
  end

  # O texto da data em cada linha, na ordem dos ids pedidos.
  def datas(tabela, coluna, ids)
    linhas = conexao.select_rows("SELECT id, #{conexao.quote_column_name(coluna)} FROM #{tabela}")
    por_id = linhas.to_h { |id, data| [id.to_i, data&.to_s] }
    ids.map { |id| por_id.fetch(id) }
  end

  def desligamentos(ids) = datas("dismissals", "date", ids)
  def admissoes(ids) = datas("enrollments", "admission_date", ids)

  def migrar(direcao = :up)
    migration = described_class.new
    migration.verbose = false
    migration.public_send(direcao)
  end

  it "leva cada desligamento ao último dia do próprio mês" do
    casos = {
      "2026-04-01" => "2026-04-30",
      "2026-05-17" => "2026-05-31",
      "2026-01-31" => "2026-01-31",
      "2026-03-31" => "2026-03-31",
      "2026-02-01" => "2026-02-28",
      "2024-02-01" => "2024-02-29",
      "2024-02-29" => "2024-02-29",
      "2025-12-01" => "2025-12-31",
      "2025-12-31" => "2025-12-31",
      nil => nil,
    }
    ids = casos.keys.map { |data| desligamento(data) }

    migrar

    expect(desligamentos(ids)).to eq(casos.values)
  end

  it "leva cada admissão ao dia 1 do próprio mês" do
    casos = {
      "2026-03-01" => "2026-03-01",
      "2026-05-17" => "2026-05-01",
      "2026-01-31" => "2026-01-01",
      "2024-02-29" => "2024-02-01",
      "2025-12-31" => "2025-12-01",
      nil => nil,
    }
    ids = casos.keys.map { |data| matricula(data) }

    migrar

    expect(admissoes(ids)).to eq(casos.values)
  end

  it "roda duas vezes sem mudar mais nada" do
    desligados = ["2026-04-01", "2024-02-29", "2025-12-15", nil].map { |data| desligamento(data) }
    admitidas = ["2026-03-01", "2024-02-29", nil].map { |data| matricula(data) }

    migrar
    depois_de_uma = [desligamentos(desligados), admissoes(admitidas)]
    migrar

    expect([desligamentos(desligados), admissoes(admitidas)]).to eq(depois_de_uma)
  end

  it "não mexe na hora da última alteração nem cria versão no histórico" do
    desligado = desligamento("2026-04-01")
    admitida = matricula("2026-05-17")
    versoes = PaperTrail::Version.count

    migrar

    expect(PaperTrail::Version.count).to eq(versoes)
    expect(datas("dismissals", "updated_at", [desligado]).first).to start_with(gravado_em)
    expect(datas("enrollments", "updated_at", [admitida]).first).to start_with(gravado_em)
  end

  it "na volta, põe o desligamento no dia 1 e deixa a admissão como está" do
    desligados = ["2026-04-01", "2026-05-17", "2024-02-29", "2025-12-31", nil].map { |data| desligamento(data) }
    admitidas = ["2026-03-01", "2026-05-17", nil].map { |data| matricula(data) }

    migrar
    migrar(:down)

    expect(desligamentos(desligados)).to eq(["2026-04-01", "2026-05-01", "2024-02-01", "2025-12-01", nil])
    expect(admissoes(admitidas)).to eq(["2026-03-01", "2026-05-01", nil])
  end

  it "não usa model da aplicação" do
    fonte = Rails.root.join("db/migrate/20261228120000_move_month_dates_to_month_ends.rb").read
    expect(fonte).not_to match(/\b(Dismissal|Enrollment)\b/)
  end
end
