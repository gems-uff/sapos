# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O formulário de Processo de Ranking (/ranking_processes/new) abre com uma
# configuração de ranking nova para preencher. A configuração exige ao menos um
# processo, o formulário não tem onde informá-lo, e o que está sendo criado não
# conta: a gravação é sempre recusada.
RSpec.describe "Configuração de ranking nova pelo formulário de processo de ranking", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-ranking@ic.uff.br", "Adm")
    @seletor = FactoryBot.create(:ranking_machine)
    @existente = FactoryBot.create(:ranking_config, name: "Ranking existente", default_column: "Media")
  end

  def configuracao_nova
    {
      name: "Ranking novo", behavior_on_invalid_condition: Admissions::RankingConfig::IGNORE_CONDITION,
      behavior_on_invalid_ranking: Admissions::RankingConfig::IGNORE_RANKING,
      ranking_columns: { "0" => "", "1700000001" => { name: "Media", order: Admissions::RankingColumn::DESC } },
      ranking_groups: { "0" => "" },
    }
  end

  def processo(configuracao)
    { ranking_config: configuracao, ranking_machine: @seletor.id.to_s, order: "1", step: "1", vacancies: "", group: "" }
  end

  # Controle: o formulário que a tela abre é mesmo o da configuração nova, sem
  # lugar para os processos dela.
  it "abre com os campos da configuração nova, sem os processos" do
    get new_ranking_process_path

    campos = Nokogiri::HTML(response.body).css("[name^='record[ranking_config]']").map { |campo| campo["name"] }
    expect(campos).to include("record[ranking_config][name]", "record[ranking_config][ranking_columns][0]")
    expect(campos.join).not_to include("ranking_processes")
  end

  # Controle: com uma configuração existente, o processo grava.
  it "grava o processo numa configuração existente" do
    dados = { id: @existente.id.to_s, name: @existente.name }

    expect { post ranking_processes_path, params: { record: processo(dados) } }
      .to change { @existente.ranking_processes.count }.by(1)
  end

  # Controle: os mesmos dados gravam pela tela de Configurações de Ranking.
  it "grava a configuração nova pela tela dela" do
    record = configuracao_nova.merge(
      ranking_processes: { "0" => "", "1700000002" => { ranking_machine: @seletor.id.to_s, order: "1", step: "1" } }
    )

    expect { post ranking_configs_path, params: { record: record } }.to change(Admissions::RankingConfig, :count).by(1)
  end

  it "grava a configuração nova junto com o processo", pending: "issue #837" do
    expect { post ranking_processes_path, params: { record: processo(configuracao_nova) } }
      .to change(Admissions::RankingConfig, :count).by(1)
  end
end
