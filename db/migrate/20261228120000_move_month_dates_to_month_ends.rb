# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Datas de mês e ano valem pelo mês inteiro: a de fim é gravada no último dia do
# mês e a de início, no dia 1. O modelo passou a garantir isso ao gravar o
# desligamento e a admissão; aqui vai para a mesma regra o que já estava gravado.
#
# É só SQL: não passa por validação, não muda updated_at e não cria versão no
# histórico. O dia de quem estava gravado em outro dia do mês se perde.
#
# A função de data difere entre os bancos, e em cada um deles ela devolve NULL
# para a data nula ou inválida: a comparação do WHERE não vale para essa linha,
# que fica como está, assim como a que já está no dia certo.
class MoveMonthDatesToMonthEnds < ActiveRecord::Migration[8.1]
  def up
    move(:dismissals, :date, last_day_of(:date))
    move(:enrollments, :admission_date, first_day_of(:admission_date))
  end

  # A admissão não volta: o formulário já a gravava no dia 1, e o dia da que
  # estava em outro não existe mais.
  def down
    move(:dismissals, :date, first_day_of(:date))
  end

  private
    def move(table, column, day)
      execute("UPDATE #{table} SET #{column} = #{day} WHERE #{column} <> #{day}")
    end

    def first_day_of(column)
      return "date(#{column}, 'start of month')" if sqlite?
      "DATE_ADD(LAST_DAY(#{column}), INTERVAL 1 - DAYOFMONTH(LAST_DAY(#{column})) DAY)"
    end

    def last_day_of(column)
      return "date(#{column}, 'start of month', '+1 month', '-1 day')" if sqlite?
      "LAST_DAY(#{column})"
    end

    def sqlite?
      connection.adapter_name.downcase.start_with?("sqlite")
    end
end
