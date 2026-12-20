# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Mudar os parametros de uma consulta toca as notificacoes dela
# (Query#after_update_query). A guarda compara os parametros com os ids
# guardados numa variavel de instancia antes da mudanca, e essa variavel nunca
# e zerada: um segundo update do mesmo objeto, que so troca o nome, tambem
# toca, e cada toque grava uma versao da notificacao no historico.
RSpec.describe Query, "notificações tocadas ao mudar os parâmetros", type: :model do
  before(:each) do
    @query = FactoryBot.create(:query, sql: "SELECT id FROM users")
    @notificacao = FactoryBot.create(:notification, query: @query)
  end

  def mudar_parametros(query)
    query.update!(params_attributes: [{ name: "novo", value_type: QueryParam::VALUE_STRING, default_value: "x" }])
  end

  def tocada?
    @notificacao.reload.updated_at > 1.day.ago
  end

  it "toca as notificações quando os parâmetros mudam" do
    @notificacao.update_column(:updated_at, 2.days.ago)

    mudar_parametros(@query)

    expect(tocada?).to be(true)
  end

  it "não toca quando a consulta recarregada só muda o nome" do
    mudar_parametros(@query)
    @notificacao.update_column(:updated_at, 2.days.ago)

    Query.find(@query.id).update!(name: "Outro nome")

    expect(tocada?).to be(false)
  end

  it "não toca quando o mesmo objeto, depois de mudar os parâmetros, só muda o nome",
    pending: "issue #800" do
    mudar_parametros(@query)
    @notificacao.update_column(:updated_at, 2.days.ago)

    @query.update!(name: "Outro nome")

    expect(tocada?).to be(false)
  end
end
