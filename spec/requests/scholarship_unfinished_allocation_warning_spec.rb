# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O aviso lembra de preencher a Data de Encerramento da alocação anterior, mas
# diz que a bolsa ainda está alocada e pede para fechá-la antes de criar a nova,
# que já foi gravada. Os exemplos não fixam a redação: vale qualquer texto sem
# essas duas afirmações que nomeie a data que falta.
RSpec.describe "Aviso de alocação anterior sem encerramento", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-aviso-bolsa@ic.uff.br", "Adm")
    @nivel = FactoryBot.create(:level)
    @bolsa = FactoryBot.create(:scholarship, level: @nivel,
      start_date: Date.new(2020, 1, 1), end_date: Date.new(2030, 12, 31))
    # A anterior chega ao fim no prazo, em dezembro de 2020, sem encerramento.
    FactoryBot.create(:scholarship_duration, scholarship: @bolsa, enrollment: nova_matricula,
      start_date: Date.new(2020, 1, 1), end_date: Date.new(2020, 12, 1))
    @matricula = nova_matricula
  end

  def nova_matricula
    FactoryBot.create(:enrollment, level: @nivel, admission_date: Date.new(2020, 1, 1))
  end

  def data(campo, ano, mes)
    { "#{campo}(3i)" => "1", "#{campo}(2i)" => mes.to_s, "#{campo}(1i)" => ano.to_s }
  end

  # A alocação nova vai do mês dado até dezembro de 2024.
  def campos(ano, mes)
    { record: { scholarship: @bolsa.id, enrollment: @matricula.id, obs: "Nova" }
      .merge(data(:start_date, ano, mes), data(:end_date, 2024, 12)) }
  end

  def nova_alocacao
    ScholarshipDuration.find_by(enrollment_id: @matricula.id)
  end

  def cria_alocacao
    post scholarship_durations_path, params: campos(2024, 1)
  end

  def edita_alocacao
    alocacao = FactoryBot.create(:scholarship_duration, scholarship: @bolsa, enrollment: @matricula,
      start_date: Date.new(2024, 1, 1), end_date: Date.new(2024, 12, 1))
    patch scholarship_duration_path(alocacao), params: campos(2024, 1)
  end

  # Só o texto do aviso: a lista tem uma coluna "Data de Encerramento".
  def aviso_na_tela
    follow_redirect!
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body).css(".warning-message").text.squish
  end

  def expect_aviso_verdadeiro
    aviso = aviso_na_tela
    aggregate_failures do
      expect(aviso).not_to match(/ainda está alocada/i)
      expect(aviso).not_to match(/antes de criar/i)
      expect(aviso).to match(/data de encerramento/i)
    end
  end

  it "grava a alocação criada e avisa (controle)" do
    cria_alocacao
    expect(nova_alocacao).to have_attributes(start_date: Date.new(2024, 1, 1), obs: "Nova")
    expect(aviso_na_tela).to be_present
  end

  it "grava a alocação editada e avisa (controle)" do
    edita_alocacao
    expect(nova_alocacao).to have_attributes(start_date: Date.new(2024, 1, 1), obs: "Nova")
    expect(aviso_na_tela).to be_present
  end

  it "recusa a que começa com a anterior valendo (controle)" do
    post scholarship_durations_path, params: campos(2020, 12)
    expect(response).to have_http_status(:ok)
    expect(nova_alocacao).to be_nil
  end

  it "diz, ao criar, que falta o encerramento da anterior", pending: "issue #830" do
    cria_alocacao
    expect_aviso_verdadeiro
  end

  it "diz, ao editar, que falta o encerramento da anterior", pending: "issue #830" do
    edita_alocacao
    expect_aviso_verdadeiro
  end
end
