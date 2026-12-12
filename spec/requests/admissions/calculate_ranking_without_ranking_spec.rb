# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# "Calcular ranking" sem ranking escolhido chama generate_ranking em nil.
RSpec.describe "Calcular ranking sem ranking", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "no_ranking_admin@ic.uff.br")
    template = create_admission_template("Inscrição", { "nota" => Admissions::FormField::NUMBER })
    @process = create_closed_admission_process(template, simple_url: "no-ranking")
  end

  it "calcula sem erro com um ranking escolhido" do
    ranking = FactoryBot.create(:ranking_config, name: "Geral", default_column: "nota")
    chosen = FactoryBot.create(:admission_process_ranking, admission_process: @process, ranking_config: ranking, order: 1)
    post calculate_ranking_admission_process_path(@process), params: { admission_process_ranking_id: chosen.id }
    expect(flash[:error]).to be_nil
  end

  it "explica a falta de ranking sem notificar exceção" do
    expect(ExceptionNotifier).not_to receive(:notify_exception)
    post calculate_ranking_admission_process_path(@process)
    expect(flash[:error]).to eq(
      I18n.t("active_scaffold.admissions/admission_process.rankings.none")
    )
  end

  it "avisa que o ranking pedido não existe no edital, sem notificar" do
    ranking = FactoryBot.create(:ranking_config, name: "Geral", default_column: "nota")
    FactoryBot.create(:admission_process_ranking, admission_process: @process, ranking_config: ranking, order: 1)
    expect(ExceptionNotifier).not_to receive(:notify_exception)
    post calculate_ranking_admission_process_path(@process), params: { admission_process_ranking_id: 0 }
    expect(flash[:error]).to eq(
      I18n.t("active_scaffold.admissions/admission_process.rankings.not_found")
    )
  end

  it "na página Rankings, edital sem ranking mostra o aviso e não oferece o botão" do
    get rankings_admission_process_path(@process)
    expect(response.body).to include(
      I18n.t("active_scaffold.admissions/admission_process.rankings.none")
    )
    expect(response.body).not_to include("Calcular ranking")
  end

  it "na página Rankings, edital com ranking oferece o botão" do
    ranking = FactoryBot.create(:ranking_config, name: "Geral", default_column: "nota")
    FactoryBot.create(:admission_process_ranking, admission_process: @process, ranking_config: ranking, order: 1)
    get rankings_admission_process_path(@process)
    expect(response.body).to include("Calcular ranking")
  end
end
