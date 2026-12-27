# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Tabela verdade da troca de turma (spec/support/switch_effect_table.rb): a
# troca efetivada e a adição mais antiga.
RSpec.describe "Troca de turma na secretaria: tabela verdade", type: :request do
  include_examples "tabela verdade da troca de turma",
    "troca efetivada", :insertion_older
end
