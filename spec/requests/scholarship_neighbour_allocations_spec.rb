# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O formulário da bolsa e o da matrícula trazem uma linha por alocação, e o
# mesmo envio pode mudar várias. A sobreposição é conferida linha a linha contra
# o que está no banco (student_has_other_scholarship_duration e
# if_scholarship_is_not_with_another_student), isto é, contra as datas antigas
# das outras linhas do envio.
#
# A, a primeira alocação, vai de janeiro a junho de 2026; B, a segunda, de julho
# a dezembro.
RSpec.describe "Alocacoes de bolsa vizinhas no mesmo envio", type: :request do
  before(:each) do
    FactoryBot.create(:custom_variable, variable: "enable_advisor_accreditation_validation", value: "no")
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-vizinhas@ic.uff.br", "Adm")
    @nivel = FactoryBot.create(:level)
    @bolsa = nova_bolsa
    @matricula = nova_matricula
  end

  def nova_bolsa
    FactoryBot.create(:scholarship, level: @nivel, start_date: Date.new(2020, 1, 1), end_date: Date.new(2030, 12, 1))
  end

  def nova_matricula
    FactoryBot.create(:enrollment, level: @nivel, admission_date: Date.new(2020, 1, 1))
  end

  def alocar(bolsa, matricula, inicio, fim)
    FactoryBot.create(:scholarship_duration, scholarship: bolsa, enrollment: matricula,
      start_date: Date.new(2026, inicio, 1), end_date: Date.new(2026, fim, 1))
  end

  # O que o navegador manda ao gravar o formulário sem mexer em nada, inclusive a
  # linha em branco do fim. O id do seletor de registro o JavaScript tira de
  # data-rs-options; sem registro escolhido, o "id" dali é o nome da janela.
  def valor_do_campo(campo)
    return (campo.at_css("option[selected]") || campo.at_css("option"))&.[]("value").to_s if campo.name == "select"
    return campo.text.strip if campo.name == "textarea"
    return campo["value"].to_s if campo["data-rs-options"].nil?
    JSON.parse(campo["data-rs-options"])["id"].then { |id| id.is_a?(Integer) ? id.to_s : "" }
  end

  def formulario
    get "#{@tela}/edit"
    expect(response).to have_http_status(:ok)
    campos = Nokogiri::HTML(response.body).at_css("form").css("input[name], select[name], textarea[name]")
    campos = campos.reject { |c| c["type"] == "submit" || (c["type"] == "checkbox" && !c["checked"]) }
    campos.to_h { |campo| [campo["name"], valor_do_campo(campo)] }
  end

  def linha(chave, campo)
    "record[scholarship_durations][#{chave}][#{campo}]"
  end

  def enviar(mudancas)
    patch @tela, params: URI.encode_www_form(formulario.merge(mudancas).to_a)
  end

  def fim_de_a(mes)
    { linha(@a.id, "end_date(2i)") => mes.to_s }
  end

  def inicio_de_b(mes)
    { linha(@b.id, "start_date(2i)") => mes.to_s }
  end

  def meses_gravados
    [@a, @b].map { |alocacao| alocacao.reload.then { |a| [a.start_date.month, a.end_date.month] } }
  end

  def espera_gravado(*meses)
    expect(meses_gravados).to eq(meses)
    expect(response).to have_http_status(:redirect)
  end

  def espera_recusado(mensagem)
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(mensagem)
    expect(meses_gravados).to eq([[1, 6], [7, 12]])
  end

  um_aluno = I18n.t("activerecord.errors.models.scholarship_duration.enrollment_and_scholarship_uniqueness")
  uma_bolsa = I18n.t("activerecord.errors.models.scholarship_duration.start_date_before_scholarship_end_date")

  {
    "na bolsa, com dois alunos" => uma_bolsa,
    "na bolsa, com o mesmo aluno" => um_aluno,
    "na matricula, com duas bolsas" => um_aluno,
  }.each do |caso, mensagem|
    describe caso do
      before(:each) do
        @a = alocar(@bolsa, @matricula, 1, 6)
        @b = alocar(
          caso.include?("duas bolsas") ? nova_bolsa : @bolsa,
          caso.include?("dois alunos") ? nova_matricula : @matricula, 7, 12
        )
        @tela = caso.start_with?("na bolsa") ? "/scholarships/#{@bolsa.id}" : "/enrollments/#{@matricula.id}"
      end

      it "grava o formulario sem mudanca (controle)" do
        enviar({})
        espera_gravado([1, 6], [7, 12])
      end

      it "encolhe so a primeira (controle)" do
        enviar(fim_de_a(5))
        espera_gravado([1, 5], [7, 12])
      end

      it "recusa a sobreposicao de verdade, com A ate agosto e B desde junho (controle)" do
        enviar(fim_de_a(8).merge(inicio_de_b(6)))
        espera_recusado(mensagem)
      end

      it "adianta a fronteira em dois envios, encolhendo A antes (controle)" do
        enviar(fim_de_a(5))
        enviar(inicio_de_b(6))
        espera_gravado([1, 5], [6, 12])
      end

      it "atrasa a fronteira em dois envios, encolhendo B antes (controle)" do
        enviar(inicio_de_b(8))
        enviar(fim_de_a(7))
        espera_gravado([1, 7], [8, 12])
      end

      it "adianta a fronteira num envio so", pending: "issue #852" do
        enviar(fim_de_a(5).merge(inicio_de_b(6)))
        espera_gravado([1, 5], [6, 12])
      end

      it "atrasa a fronteira num envio so", pending: "issue #852" do
        enviar(fim_de_a(7).merge(inicio_de_b(8)))
        espera_gravado([1, 7], [8, 12])
      end
    end
  end

  # A bolsa está com um aluno até dezembro; ele a encerra em junho, e outro a
  # recebe em julho.
  describe "troca de bolsista" do
    before(:each) do
      @a = alocar(@bolsa, @matricula, 1, 12)
      @outro = nova_matricula
      @tela = "/scholarships/#{@bolsa.id}"
    end

    def encerrar_a
      { linha(@a.id, "cancel_date(2i)") => "6", linha(@a.id, "cancel_date(1i)") => "2026" }
    end

    # A linha em branco que o formulário já traz.
    def novo_bolsista
      em_branco = formulario.keys.grep(/scholarship_durations\]\[\d+\]\[enrollment\]/).last[/\[(\d+)\]/, 1]
      { "enrollment" => @outro.id, "start_date(2i)" => 7, "start_date(1i)" => 2026,
        "end_date(2i)" => 12, "end_date(1i)" => 2026 }
        .to_h { |campo, valor| [linha(em_branco, campo), valor.to_s] }
    end

    def espera_troca
      expect(@a.reload.cancel_date).to eq(Date.new(2026, 6, 30))
      expect(@outro.scholarship_durations.pluck(:start_date)).to eq([Date.new(2026, 7, 1)])
    end

    it "grava em dois envios, o encerramento antes (controle)" do
      enviar(encerrar_a)
      enviar(novo_bolsista)
      espera_troca
    end

    it "recusa o novo bolsista sem o encerramento (controle)" do
      enviar(novo_bolsista)
      expect(response.body).to include(uma_bolsa)
      expect(ScholarshipDuration.count).to eq(1)
    end

    it "grava num envio so", pending: "issue #852" do
      enviar(encerrar_a.merge(novo_bolsista))
      espera_troca
    end
  end
end
