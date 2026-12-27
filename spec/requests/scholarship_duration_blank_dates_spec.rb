# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# As duas validações de sobreposição de bolsa comparam as datas da alocação sem
# conferir se vieram preenchidas (student_has_other_scholarship_duration e
# if_scholarship_is_not_with_another_student). Só quando o aluno ou a bolsa já
# tem outra alocação há com o que comparar, e a data em branco quebra a conta.
RSpec.describe "Alocacao de bolsa com data obrigatoria em branco", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-alocacao@ic.uff.br", "Adm")
    @nivel = FactoryBot.create(:level)
    @bolsa = nova_bolsa
    @matricula = nova_matricula
    @existente = FactoryBot.create(
      :scholarship_duration, scholarship: @bolsa, enrollment: @matricula,
      start_date: Date.new(2026, 4, 1), end_date: Date.new(2026, 6, 1)
    )
  end

  def nova_bolsa
    FactoryBot.create(:scholarship, level: @nivel, start_date: Date.new(2020, 1, 1), end_date: Date.new(2030, 12, 1))
  end

  def nova_matricula
    FactoryBot.create(:enrollment, level: @nivel, admission_date: Date.new(2020, 1, 1))
  end

  # O formulário manda mês e ano de cada data; nil é o campo em branco.
  def data(campo, valor)
    { "#{campo}(3i)" => (valor ? "1" : ""), "#{campo}(2i)" => valor&.month.to_s, "#{campo}(1i)" => valor&.year.to_s }
  end

  def campos(bolsa, matricula, inicio, fim)
    { record: { scholarship: bolsa.id, enrollment: matricula.id }.merge(data(:start_date, inicio), data(:end_date, fim)) }
  end

  def alocar(bolsa, matricula, inicio, fim)
    post scholarship_durations_path, params: campos(bolsa, matricula, inicio, fim)
  end

  def espera_recusa_por_campo_em_branco
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("errors.messages.blank"))
    expect(ScholarshipDuration.count).to eq(1)
  end

  em_branco = {
    "a data de inicio" => [nil, Date.new(2026, 8, 1)],
    "a data limite" => [Date.new(2026, 1, 1), nil],
  }

  # Controles do cenário.
  it "grava com as datas preenchidas e sem sobreposicao" do
    alocar(@bolsa, nova_matricula, Date.new(2026, 7, 1), Date.new(2026, 8, 1))

    expect(ScholarshipDuration.count).to eq(2)
  end

  em_branco.each do |campo, datas|
    it "recusa #{campo} em branco quando nem o aluno nem a bolsa tem alocacao" do
      alocar(nova_bolsa, nova_matricula, *datas)

      espera_recusa_por_campo_em_branco
    end
  end

  em_branco.each do |campo, datas|
    it "recusa #{campo} em branco quando a bolsa ja teve outro aluno", pending: "issue #812" do
      alocar(@bolsa, nova_matricula, *datas)

      espera_recusa_por_campo_em_branco
    end

    it "recusa #{campo} em branco quando o aluno ja teve outra bolsa", pending: "issue #812" do
      alocar(nova_bolsa, @matricula, *datas)

      espera_recusa_por_campo_em_branco
    end
  end

  describe "na edicao" do
    before(:each) do
      @segunda = FactoryBot.create(
        :scholarship_duration, scholarship: @bolsa, enrollment: nova_matricula,
        start_date: Date.new(2026, 7, 1), end_date: Date.new(2026, 8, 1)
      )
    end

    def editar(inicio, fim)
      patch scholarship_duration_path(@segunda), params: campos(@bolsa, @segunda.enrollment, inicio, fim)
    end

    # Controle do cenário.
    it "grava a data de inicio preenchida" do
      editar(Date.new(2026, 8, 1), Date.new(2026, 8, 1))

      expect(@segunda.reload.start_date).to eq(Date.new(2026, 8, 1))
    end

    it "recusa a data de inicio em branco", pending: "issue #812" do
      editar(nil, Date.new(2026, 8, 1))

      expect(response).to have_http_status(:ok)
      expect(response.body).to include(I18n.t("errors.messages.blank"))
      expect(@segunda.reload.start_date).to eq(Date.new(2026, 7, 1))
    end
  end
end
