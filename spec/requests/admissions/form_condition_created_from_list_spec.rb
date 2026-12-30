# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Na lista, a célula da condição vazia traz "Criar Novo", que abre a tela da
# condição e devia ligar a que se cria ao registro da linha. Quem faz a ligação
# é o active_scaffold, pela associação inversa em Admissions::FormCondition; sem
# ela, a condição é gravada e não fica em registro nenhum.
RSpec.describe "Condição criada pelo link da lista", type: :request do
  before(:each) do
    FactoryBot.create(:form_field, name: "linha")
    sign_in create_confirmed_user([FactoryBot.create(:role_coordenacao)], "coord.criar@ic.uff.br", "Coord")
  end

  # Segue o link "Criar Novo" da célula e envia o que o editor de condição envia
  # (form_condition_widget.js) para o endereço do formulário que ele abre.
  def create_from_list(list_path, column)
    get list_path
    get Nokogiri::HTML(response.body).at_css("td.#{column}-column a")["href"]
    form = Nokogiri::HTML(response.body).at_css("form[action*='form_conditions']")
    post form["action"], params: { record: {
      mode: Admissions::FormCondition::CONDITION, form_conditions: { "0" => "" },
      field: "linha", condition: Admissions::FormCondition::EQUALS, value: "Redes"
    } }
  end

  {
    "comitê" => [:admission_committee, :form_condition],
    "configuração de ranking" => [:ranking_config, :form_condition],
    "configuração de relatório" => [:admission_report_config, :form_condition],
    "aprovação na fase" => [:admission_phase, :approval_condition],
    "permanência na fase" => [:admission_phase, :keep_in_phase_condition],
    "seletor de ranking" => [:ranking_machine, :form_condition],
  }.each do |label, (factory, column)|
    not_linked = ["permanência na fase", "seletor de ranking"].include?(label)
    options = not_linked ? { pending: "issue #850" } : {}
    it "fica ligada ao registro: #{label}#{" (controle)" unless not_linked}", **options do
      record = FactoryBot.create(factory)

      expect { create_from_list("/#{factory.to_s.pluralize}", column) }
        .to change(Admissions::FormCondition, :count).by(1)
      expect(record.reload.public_send(column)).to eq(Admissions::FormCondition.last)
    end
  end
end
