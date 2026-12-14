# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O SQL que Query#execute devolve em `:query` e o que a simulacao da
# notificacao e da assercao mostra (queries/_show_sql). Os outros specs leem so
# as linhas do resultado, e o mutant mostrou que a chave podia sumir, ou vir
# nil, sem que nenhum deles percebesse.
RSpec.describe Query, "SQL que o execute devolve", type: :model do
  it "devolve o SQL gerado com o valor do parametro no lugar do marcador" do
    query = Query.create!(
      name: "Por nome", sql: "SELECT id FROM users WHERE name = :nome",
      params_attributes: [{ name: "nome", value_type: QueryParam::VALUE_STRING, default_value: "x" }]
    )

    resultado = query.execute(nome: "Ana")

    expect(resultado[:query]).to eq("SELECT id FROM users WHERE name = 'Ana'")
  end

  it "devolve o SQL com o valor padrao quando a simulacao nao informa o parametro" do
    query = Query.create!(
      name: "Por nome", sql: "SELECT id FROM users WHERE name = :nome",
      params_attributes: [{ name: "nome", value_type: QueryParam::VALUE_STRING, default_value: "x" }]
    )

    resultado = query.execute

    expect(resultado[:query]).to eq("SELECT id FROM users WHERE name = 'x'")
  end
end
