# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Model Concern that allows the assignment of month-year dates in Rails 6.1
module MonthYearConcern
  extend ActiveSupport::Concern

  class_methods do
    # +at+ diz em que ponta do mês a data é gravada: :beginning_of_month, a de
    # início, ou :end_of_month, a de fim. Vale já na atribuição, e não só ao
    # validar, porque outra validação do mesmo salvamento pode ler a data antes:
    # a matrícula valida os trancamentos novos antes do desligamento novo.
    #
    # O normalizes também ajusta o valor comparado em where(coluna: data) e no
    # arel_table da coluna. Para comparar com um dia qualquer, use SQL.
    def month_year_date(attribute, at: nil)
      @month_years << attribute
      normalizes attribute, with: ->(date) { date.public_send(at) } if at
    end

    def defined_month_years
      @month_years
    end
  end

  included do
    @month_years = []

    def assign_multiparameter_attributes(pairs)
      self.class.defined_month_years.each do |attribute|
        found_day = nil
        found_month = nil
        found_year = nil
        pairs.each do |name, value|
          found_day = value if name == "#{attribute}(3i)"
          found_month = value if name == "#{attribute}(2i)"
          found_year = value if name == "#{attribute}(1i)"
        end
        if found_day == "1" && found_month == "" && found_year == ""
          pairs.delete(["#{attribute}(3i)", "1"])
          pairs << ["#{attribute}(3i)", ""]
          found_day = ""
        end
        next if found_day.present? || found_month.blank? || found_year.blank?

        pairs.delete(["#{attribute}(3i)", ""]) if found_day == ""
        pairs << ["#{attribute}(3i)", "1"]
      end
      super(pairs)
    end
  end
end
