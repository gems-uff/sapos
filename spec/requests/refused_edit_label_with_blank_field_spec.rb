# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O active_scaffold calcula o to_label do registro ao redesenhar o formulário
# de uma edição recusada. Nestes cadastros o rótulo usa um campo obrigatório
# sem conferir se ele veio, e a resposta é erro 500 no lugar de "não pode ficar
# em branco". A criação não calcula o rótulo.
#
# Pela tela chegam em branco a data do desligamento, a data final da suspensão e
# o campo de busca em que se digitou sem escolher da lista. A lista de opções
# vazia (nível, etapa) o navegador barra, e a data inicial da suspensão não tem
# opção em branco: esses só chegam por pedido montado fora da tela.
RSpec.describe "Edicao recusada por campo obrigatorio em branco", type: :request do
  # Cadastro => campos que o rótulo usa.
  cadastros = {
    dismissal: %i[date],
    scholarship_suspension: %i[start_date end_date],
    class_enrollment: %i[enrollment course_class],
    thesis_defense_committee_participation: %i[enrollment professor],
    advisement_authorization: %i[level],
    accomplishment: %i[phase],
    allocation: %i[course_class],
    professor_research_area: %i[professor research_area],
    professor_research_line: %i[professor research_line],
    course_research_area: %i[course research_area],
    course_research_line: %i[research_line],
    student_major: %i[student major],
    major: %i[institution level],
  }

  # Casos em que a edição já volta com "não pode ficar em branco": o rótulo do
  # desligamento passou a aceitar a falta da data (issue #832).
  consertados = {
    dismissal: %i[date],
  }

  # O que o formulário de cada cadastro manda, além dos campos do rótulo.
  demais = {
    dismissal: %i[enrollment dismissal_reason],
    scholarship_suspension: %i[scholarship_duration active],
    class_enrollment: %i[situation],
    advisement_authorization: %i[professor start_date],
    accomplishment: %i[enrollment conclusion_date],
    allocation: %i[day start_time end_time],
    course_research_line: %i[course],
    major: %i[name],
  }

  before(:each) do
    FactoryBot.create(:custom_variable, variable: "enable_advisor_accreditation_validation", value: "no")
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm-rotulo@ic.uff.br", "Adm")
  end

  def registro(cadastro)
    case cadastro
    when :scholarship_suspension
      bolsa = FactoryBot.create(:scholarship, start_date: Date.new(2026, 1, 1), end_date: Date.new(2026, 12, 1))
      alocacao = FactoryBot.create(
        :scholarship_duration, scholarship: bolsa, enrollment: FactoryBot.create(:enrollment, level: bolsa.level),
        start_date: Date.new(2026, 1, 1), end_date: Date.new(2026, 12, 1)
      )
      FactoryBot.create(
        cadastro, scholarship_duration: alocacao, start_date: Date.new(2026, 3, 1), end_date: Date.new(2026, 5, 1)
      )
    when :professor_research_line, :course_research_line
      linha = FactoryBot.create(:research_line)
      dono = cadastro == :professor_research_line ? :professor : :course
      pessoa_ou_disciplina = FactoryBot.create(dono)
      pessoa_ou_disciplina.research_areas << linha.research_area
      FactoryBot.create(cadastro, dono => pessoa_ou_disciplina.reload, research_line: linha)
    when :accomplishment
      # A fábrica põe na matrícula o nível da etapa, sem gravar.
      FactoryBot.create(cadastro).tap { |etapa_cumprida| etapa_cumprida.enrollment.save! }
    else
      FactoryBot.create(cadastro)
    end
  end

  # A data vai como o formulário a manda: em mês e ano, com o dia escondido, que
  # é sempre 1 (mesmo em branco); no credenciamento, no texto do calendário.
  def enviado(registro, campos, em_branco: nil)
    campos.each_with_object({}) do |campo, record|
      valor = campo == em_branco ? nil : registro.public_send(campo)
      if campo.to_s.end_with?("date") && registro.is_a?(AdvisementAuthorization)
        record[campo.to_s] = valor.strftime("%d/%m/%Y")
      elsif campo.to_s.end_with?("date")
        record.merge!("#{campo}(3i)" => "1", "#{campo}(2i)" => valor&.month.to_s, "#{campo}(1i)" => valor&.year.to_s)
      else
        record[campo.to_s] = valor.is_a?(ApplicationRecord) ? valor.id.to_s : valor.to_s
      end
    end
  end

  def trocar_no_banco(campo)
    associacao = @registro.class.reflect_on_association(campo)
    return @registro.update_columns(campo => Date.new(2001, 1, 1)) if associacao.nil?

    outro = @registro.public_send(campo).dup.tap { |copia| copia.save!(validate: false) }
    @registro.update_columns(associacao.foreign_key => outro.id)
  end

  def espera_recusa_por_campo_em_branco
    expect(response).to have_http_status(:ok)
    expect(response.body).to include(I18n.t("errors.messages.blank"))
  end

  cadastros.each do |cadastro, do_rotulo|
    campos = do_rotulo + demais.fetch(cadastro, [])

    describe cadastro.to_s do
      before(:each) { @registro = registro(cadastro) }

      # Controle: com tudo preenchido, o mesmo envio grava. Os campos do rótulo
      # são trocados no banco antes, para que só o envio os reponha.
      it "grava a edicao com os campos preenchidos" do
        envio = enviado(@registro, campos)
        antes = @registro.reload.slice(*do_rotulo)
        do_rotulo.each { |campo| trocar_no_banco(campo) }
        patch polymorphic_path(@registro), params: { record: envio }

        expect(response).to have_http_status(:redirect)
        expect(@registro.class.find(@registro.id).slice(*do_rotulo)).to eq(antes)
      end

      do_rotulo.each do |campo|
        # Controle: na criação, que não calcula o rótulo, a recusa diz o motivo.
        it "recusa a criacao com #{campo} em branco" do
          post polymorphic_path(@registro.class), params: { record: enviado(@registro, campos, em_branco: campo) }

          espera_recusa_por_campo_em_branco
        end

        marca = consertados.fetch(cadastro, []).include?(campo) ? {} : { pending: "issue #842" }
        it "recusa a edicao com #{campo} em branco", **marca do
          patch polymorphic_path(@registro), params: { record: enviado(@registro, campos, em_branco: campo) }

          espera_recusa_por_campo_em_branco
        end
      end
    end
  end
end
