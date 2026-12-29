# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# "Adicionar Existente" no rodapé de um subformulário has_many. O
# active_scaffold só oferece o botão quando há registro sem dono (chave
# estrangeira nula), e a resposta passa por create_associated_record_form com
# o id da linha, que a gem procura na página para não inserir duas vezes. É o
# único caminho em que ela chama essa busca: "Adicionar" não passa por ali.
#
# Os modelos exigem o dono, então o registro órfão se grava sem validação, como
# ficou o de uma base antiga.
RSpec.describe "Adicionar existente no subformulário", type: :feature, js: true do
  let!(:role_adm) { FactoryBot.create(:role_administrador) }
  let!(:user) { create_confirmed_user([role_adm]) }
  let!(:level) { FactoryBot.create(:level, name: "Doutorado") }

  # Duração de etapa: o rodapé traz um select com os órfãos e um botão. Nas
  # telas cujo rodapé abre o record_select, o órfão já esbarra no servidor.
  describe "pelo select do rodapé" do
    let!(:phase) { FactoryBot.create(:phase, name: "Pedido de Banca") }
    let!(:orphan) do
      FactoryBot.create(:phase_duration, phase: phase, level: level, deadline_days: 7).tap do |duration|
        duration.update_columns(phase_id: nil)
      end
    end
    let(:subform) { "#as_phases-#{phase.id}-phase_durations-subform" }

    before(:each) do
      login_as(user)
      visit "/phases"
      find("#as_phases-edit-#{phase.id}-link").click
      wait_for_ajax
      expect(page).to have_css(subform)
    end

    def linhas_do_orfao
      "input[type=hidden][name$='[id]'][value='#{orphan.id}']"
    end

    it "controle: Adicionar insere uma linha nova em branco" do
      linhas = page.all("#{subform} .sub-form-record").size
      within(subform) { find("a.as_create_another").click }
      expect(page).to have_css("#{subform} .sub-form-record", count: linhas + 1)
    end

    it "insere a linha do registro escolhido, uma vez só" do
      expect(page).to have_no_css("#{subform} #{linhas_do_orfao}", visible: :all)
      within(subform) do
        find("select[name=associated_id]").find(:option, text: "7 dias").select_option
        find("a.as_add_existing").click
      end
      expect(page).to have_css("#{subform} #{linhas_do_orfao}", visible: :all, count: 1)

      within(subform) { find("a.as_add_existing").click }
      wait_for_ajax
      expect(page).to have_css("#{subform} #{linhas_do_orfao}", visible: :all, count: 1)
    end
  end
end
