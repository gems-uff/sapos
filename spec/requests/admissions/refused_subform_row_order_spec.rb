# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Os subformulários da seleção que têm ordem desenham as linhas por ela, e, na
# mesma ordem, pelo id. O formulário que o servidor recusa volta com o que foi
# enviado: a linha nova ainda não tem id, e a ordem dela pode vir em branco ou
# repetir a de outra. Nada disso pode derrubar o formulário (#859). A linha
# gravada sem ordem fica no começo, onde o banco a põe, porque a tela renumera
# as linhas pela posição, e salvar não pode mudar a sequência que valia.
RSpec.describe "Ordem das linhas do subformulário na seleção", type: :request do
  include AdmissionsScenarioHelpers

  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.ordem@ic.uff.br", "Adm")
  end

  # O valor de cada campo de ordem do subformulário, na ordem da página, com o
  # id da linha, que é nil na linha nova.
  def shown_rows(*path)
    prefix = "record" + path.map { |part| "[#{part}]" }.join
    fields = Nokogiri::HTML(response.body).css("input[name^='#{prefix}[']").to_h { |input| [input["name"], input["value"]] }
    fields.filter_map do |name, value|
      row = name[/\A#{Regexp.escape(prefix)}\[[^\[\]]+\](?=\[order\]\z)/]
      [fields["#{row}[id]"]&.to_i, value.to_s] if row
    end
  end

  def code_configuration
    JSON.dump(code_field("1")[:configuration])
  end

  # Scaffold e subformulário, factory do pai e da linha, e o campo que, em
  # branco, faz o servidor recusar o envio, com o nome que a mensagem lhe dá.
  subforms = [
    ["admission_processes", :phases, :admission_process, :admission_process_phase, :name, "Nome"],
    ["admission_processes", :rankings, :admission_process, :admission_process_ranking, :name, "Nome"],
    ["ranking_configs", :ranking_processes, :ranking_config, :ranking_process, :name, "Nome"],
    ["form_templates", :fields, :form_template, :form_field, :name, "Nome"],
    ["consolidation_templates", :fields, :form_template, :form_field, :name, "Nome"],
    ["admission_report_configs", :groups, :admission_report_config, :admission_report_group, :name, "Nome"],
    ["admission_report_groups", :columns, :admission_report_group, :admission_report_column, :mode, "Tipo"],
  ]

  def parent_attributes(scaffold)
    return {} unless scaffold == "consolidation_templates"

    { template_type: Admissions::FormTemplate::CONSOLIDATION_FORM }
  end

  # O que a factory da linha não resolve sozinha com aquele pai.
  def row_attributes(scaffold)
    return {} unless scaffold == "consolidation_templates"

    { field_type: Admissions::FormField::CODE, configuration: code_configuration }
  end

  # A linha nova como o formulário a manda, válida em tudo.
  def new_row(scaffold, association)
    case association
    when :phases
      { admission_phase: FactoryBot.create(:admission_phase, name: "Fase nova").id.to_s }
    when :rankings
      { ranking_config: FactoryBot.create(:ranking_config, name: "Ranking novo").id.to_s }
    when :ranking_processes
      { ranking_machine: FactoryBot.create(:ranking_machine, name: "Seletor novo").id.to_s, step: "1" }
    when :fields
      { name: "Campo novo", field_type: Admissions::FormField::TEXT, configuration: "{}" }
        .merge(row_attributes(scaffold))
    when :groups
      new_group
    when :columns
      { name: "coluna" }
    end
  end

  def new_group
    {
      mode: Admissions::AdmissionReportGroup::FIELD, pdf_format: Admissions::AdmissionReportGroup::TABLE,
      operation: Admissions::AdmissionReportGroup::INCLUDE,
    }
  end

  subforms.each do |scaffold, association, factory, row_factory, required, label|
    describe "#{association} em #{scaffold}" do
      before(:each) do
        @parent = FactoryBot.create(factory, **parent_attributes(scaffold))
        # A configuração de ranking nasce com um processo sem ordem.
        @parent.public_send(association).destroy_all
        @path = "/#{scaffold}/#{@parent.id}"
      end

      # O belongs_to da linha tem o nome da factory do pai.
      define_method(:create_rows) do |*orders|
        orders.map { |order| FactoryBot.create(row_factory, factory => @parent, order: order, **row_attributes(scaffold)) }
      end

      define_method(:refused_with) do |*rows, order:|
        sent = rows.to_h { |row| [row.id.to_s, { id: row.id.to_s, order: row.order.to_s }] }
        sent["1700000000000"] = new_row(scaffold, association).merge(order: order)
        put @path, params: { record: { required => "", association => { "0" => "" }.merge(sent) } }

        expect(response).to have_http_status(:ok)
        expect(Nokogiri::HTML(response.body).css(".errorExplanation").text).to include("#{label} não pode ficar em branco")
      end

      it "volta com a linha nova na ordem dela (controle)" do
        second, first = create_rows(2, 1)
        refused_with(second, first, order: "3")

        expect(shown_rows(association)).to eq([[first.id, "1"], [second.id, "2"], [nil, "3"]])
      end

      it "volta com a linha nova sem ordem no fim" do
        second, first = create_rows(2, 1)
        refused_with(second, first, order: "")

        expect(shown_rows(association)).to eq([[first.id, "1"], [second.id, "2"], [nil, ""]])
      end

      it "volta com a linha nova de ordem repetida depois da gravada" do
        second, first = create_rows(2, 1)
        refused_with(second, first, order: "1")

        expect(shown_rows(association)).to eq([[first.id, "1"], [nil, "1"], [second.id, "2"]])
      end

      it "abre com as linhas gravadas pela ordem e, na mesma ordem, pelo id (controle)" do
        third, first, fourth, second = create_rows(2, 1, 2, 1)
        get "#{@path}/edit"

        expect(response).to have_http_status(:ok)
        expect(shown_rows(association)).to eq([[first.id, "1"], [second.id, "1"], [third.id, "2"], [fourth.id, "2"]])
      end

      it "abre com as linhas gravadas sem ordem no começo, pelo id, como o banco as lê" do
        second, without_order, first, also_without_order = create_rows(2, nil, 1, nil)
        get "#{@path}/edit"

        expect(response).to have_http_status(:ok)
        expect(shown_rows(association)).to eq([[without_order.id, ""], [also_without_order.id, ""], [first.id, "1"], [second.id, "2"]])
        expect(shown_rows(association).map(&:first)).to eq(@parent.public_send(association).reorder(:order, :id).ids)
      end

      it "volta com a linha gravada sem ordem no começo e a nova sem ordem no fim" do
        first, without_order = create_rows(1, nil)
        refused_with(first, without_order, order: "")

        expect(shown_rows(association)).to eq([[without_order.id, ""], [first.id, "1"], [nil, ""]])
      end
    end
  end

  # Na mesma ordem e sem id, só a posição no envio distingue as linhas. A
  # ordenação do Ruby não a guarda no empate, e a troca só aparece com mais linhas.
  describe "linhas novas empatadas, em form_templates" do
    def refused_names(tied:, order:, saved: 0)
      template = FactoryBot.create(:form_template)
      sent = Array.new(saved) do |index|
        field = FactoryBot.create(:form_field, form_template: template, name: "Gravado #{index + 1}", order: index + 1)
        [field.id.to_s, { id: field.id.to_s, name: field.name, order: field.order.to_s }]
      end
      sent += Array.new(tied) do |index|
        [(1700000000000 + index).to_s, { name: "Novo #{index + 1}", field_type: Admissions::FormField::TEXT, order: order }]
      end
      put form_template_path(template), params: { record: { name: "", fields: { "0" => "" }.merge(sent.to_h) } }

      expect(response).to have_http_status(:ok)
      Nokogiri::HTML(response.body).css("input[name^='record[fields]'][name$='[name]']").map { |input| input["value"] }
    end

    def names(prefix, count)
      Array.new(count) { |index| "#{prefix} #{index + 1}" }
    end

    { "sem ordem" => "", "de mesma ordem" => "1" }.each do |kind, order|
      [9, 12].each do |count|
        it "voltam na sequência do envio: #{count} #{kind}" do
          expect(refused_names(tied: count, order: order)).to eq(names("Novo", count))
        end
      end
    end

    it "voltam na sequência do envio, depois da gravada de mesma ordem: 6 gravadas e 2 novas" do
      first, *others = names("Gravado", 6)
      expect(refused_names(saved: 6, tied: 2, order: "1")).to eq([first, "Novo 1", "Novo 2", *others])
    end
  end

  # As colunas ficam dentro da linha do grupo.
  describe "colunas dentro do grupo, em admission_report_configs" do
    before(:each) do
      @group = FactoryBot.create(:admission_report_group, order: 1)
      @second, @first = [2, 1].map do |order|
        FactoryBot.create(:admission_report_column, admission_report_group: @group, order: order)
      end
    end

    def refused_with(order:)
      columns = [@second, @first].to_h { |row| [row.id.to_s, { id: row.id.to_s, order: row.order.to_s, name: row.name }] }
      columns["1700000000000"] = { name: "coluna", order: order }
      group = { id: @group.id.to_s, order: "1", columns: { "0" => "" }.merge(columns) }
      put admission_report_config_path(@group.admission_report_config),
        params: { record: { name: "", groups: { "0" => "", @group.id.to_s => group } } }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("Nome não pode ficar em branco")
    end

    { "3" => "na ordem dela (controle)", "" => "sem ordem no fim", "1" => "de ordem repetida depois da gravada" }
      .each do |order, place|
        it "volta com a coluna nova #{place}" do
          refused_with(order: order)

          expected = [[@first.id, "1"], [@second.id, "2"]].insert(order == "1" ? 1 : 2, [nil, order])
          expect(shown_rows(:groups, @group.id, :columns)).to eq(expected)
        end
      end
  end

  # O relatório configurável da tela de editais usa os mesmos subformulários,
  # sobre uma configuração que nunca é gravada: nenhuma linha tem id.
  describe "relatório configurável, em admission_processes" do
    def refused_with(*orders)
      columns = orders.each.with_index(1).to_h { |order, key| [key.to_s, { name: "coluna", order: order }] }
      groups = orders.each.with_index(1).to_h do |order, key|
        [key.to_s, new_group.merge(order: order, columns: { "0" => "" }.merge(key == 1 ? columns : {}))]
      end
      post custom_report_generate_admission_processes_path,
        params: { record: { name: "", group_column_tabular: "", groups: { "0" => "" }.merge(groups) } }

      expect(response).to have_http_status(:ok)
      expect(session[:admission_report_config]).to be_nil
    end

    def shown_orders
      Nokogiri::HTML(response.body).css("input[name$='[order]']").group_by { |input| input["name"].include?("[columns]") }
        .transform_values { |inputs| inputs.map { |input| input["value"].to_s } }
    end

    # Sem id em nenhuma linha, a ordem repetida nunca derrubou este formulário.
    {
      ["2", "1", "3"] => [["1", "2", "3"], " (controle)"],
      ["2", "1", "1"] => [["1", "1", "2"], " (controle)"],
      ["", "2", "1"] => [["1", "2", ""], ""],
    }.each do |sent, (shown, control)|
      it "volta com os grupos e as colunas enviados com as ordens #{sent.inspect}#{control}" do
        refused_with(*sent)

        expect(shown_orders).to eq(true => shown, false => shown)
      end
    end
  end
end
