# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

FactoryBot.define do
  factory :scholarship_type_value do
    scholarship_type
    level
    value { 1500.0 }
    start_date { Date.new(2020, 1, 1) }
    end_date { nil }
  end
end
