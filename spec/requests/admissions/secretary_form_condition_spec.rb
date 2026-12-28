# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A condição do comitê, do seletor e da configuração de ranking e do relatório é
# configuração do edital, feita pela coordenação ou pelo administrador, que têm
# permissão sobre FormCondition. A secretaria gerencia esses cadastros no resto
# -- no comitê, o nome e os membros -- e vê a condição em vigor, só para leitura
# (issue #777).
RSpec.describe "Condição de comitê, de ranking e de relatório para a secretaria", type: :request do
  before(:each) do
    @secretary = create_confirmed_user([FactoryBot.create(:role_secretaria)], "condition_secretary@ic.uff.br", "Sec")
    @coordinator = create_confirmed_user([FactoryBot.create(:role_coordenacao)], "condition_coord@ic.uff.br", "Coord")
    FactoryBot.create(:form_field, name: "linha")
  end

  # O que o editor de condição envia (form_condition_widget.js)
  def condition(value)
    {
      "mode" => Admissions::FormCondition::CONDITION, "form_conditions" => { "0" => "" },
      "field" => "linha", "condition" => Admissions::FormCondition::EQUALS, "value" => value
    }
  end

  def create_committee(name)
    post admission_committees_path, params: { record: { name: name, form_condition: condition("Redes") } }
    Admissions::AdmissionCommittee.find_by!(name: name)
  end

  def create_machine(name)
    post ranking_machines_path, params: { record: { name: name, form_condition: condition("Redes") } }
    Admissions::RankingMachine.find_by!(name: name)
  end

  it "a coordenação vê o editor e grava a condição do comitê e do seletor" do
    sign_in @coordinator
    get new_admission_committee_path
    expect(response.body).to include("create_form_condition(")
    expect(create_committee("Comitê").form_condition.value).to eq("Redes")
    expect(create_machine("Seletor").form_condition.value).to eq("Redes")
  end

  it "a secretaria grava o nome do comitê, e a condição em vigor fica como está" do
    committee = FactoryBot.create(:admission_committee, name: "Comitê",
      form_condition: Admissions::FormCondition.create!(condition("Redes").except("form_conditions")))
    sign_in @secretary
    put admission_committee_path(committee), params: {
      record: { name: "Comitê novo", form_condition: condition("Banco").merge("id" => committee.form_condition_id.to_s) }
    }
    expect(committee.reload.name).to eq("Comitê novo")
    expect(committee.form_condition.value).to eq("Redes")
  end

  it "a secretaria cria o comitê e o seletor sem a condição" do
    sign_in @secretary
    expect(create_committee("Comitê").form_condition).to be_nil
    expect(create_machine("Seletor").form_condition).to be_nil
  end

  it "a secretaria muda o seletor pela configuração de ranking, menos a condição" do
    current, other = %w[Redes Banco].map do |value|
      Admissions::FormCondition.create!(condition(value).except("form_conditions"))
    end
    config = FactoryBot.create(:ranking_config)
    process = config.ranking_processes.first
    machine = process.ranking_machine
    machine.update!(form_condition: current)
    save = lambda do |user, name|
      sign_in user
      put ranking_config_path(config), params: { record: { ranking_processes: { "0" => "", process.id.to_s => {
        id: process.id.to_s, ranking_machine: { id: machine.id.to_s, name: name, form_condition: other.id.to_s }
      } } } }
      machine.reload.slice(:name, :form_condition).values
    end

    expect(save.call(@secretary, "Seletor A")).to eq(["Seletor A", current])
    expect(save.call(@coordinator, "Seletor B")).to eq(["Seletor B", other])
  end

  {
    "comitê" => [:admission_committee, :duplicate_admission_committee_path],
    "configuração de ranking" => [:ranking_config, :duplicate_ranking_config_path]
  }.each do |label, (factory, duplicate_path)|
    it "a cópia de #{label} leva a condição só para quem pode alterá-la" do
      current = Admissions::FormCondition.create!(condition("Redes").except("form_conditions"))
      record = FactoryBot.create(factory, form_condition: current)
      sign_in @coordinator
      get public_send(duplicate_path, record)
      expect(response.body).to include("create_form_condition(", "&quot;Redes&quot;")

      sign_in @secretary
      get public_send(duplicate_path, record)
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("Redes")
      expect(Nokogiri::HTML(response.body).at_css("span.form_condition-input").text).to eq("-")
    end

    it "a cópia gravada de #{label} também" do
      current = Admissions::FormCondition.create!(condition("Redes").except("form_conditions"))
      record = FactoryBot.create(factory, form_condition: current)
      copy = lambda do |user|
        sign_in user
        expect { post public_send(duplicate_path, record) }.to change(record.class, :count).by(1)
        record.class.order(:id).last
      end

      expect(copy.call(@coordinator).form_condition.value).to eq("Redes")
      expect { expect(copy.call(@secretary).form_condition).to be_nil }
        .not_to change(Admissions::FormCondition, :count)
      expect(record.reload.form_condition).to eq(current)
    end
  end

  # O relatório montado na tela do processo seletivo usa o mesmo formulário e
  # fica só na sessão
  describe "relatório configurável do processo seletivo" do
    before(:each) do
      @current = Admissions::FormCondition.create!(condition("Redes").except("form_conditions"))
      @template = create_admission_template("Inscrição", { "linha" => Admissions::FormField::STRING })
      @process = create_closed_admission_process(@template, simple_url: "secretary-condition")
      { "Ana" => "Redes", "Bia" => "Banco" }.each do |name, value|
        create_application(@process, name: name, fields: { "linha" => value })
      end
    end

    # Os candidatos do relatório montado com a condição
    def names_in_report
      post custom_report_generate_admission_processes_path, params: { record: {
        name: "Relatório", group_column_tabular: Admissions::AdmissionReportConfig::MERGE,
        form_condition: @current.id.to_s
      } }
      expect(flash[:info]).to eq("Relatório configurado")
      get complete_xls_admission_process_path(@process, format: :xlsx)
      cells = xlsx_representation(response.body)
      %w[Ana Bia].select { |name| cells.include?(name) }
    end

    it "a coordenação filtra o relatório pela condição (controle)" do
      sign_in @coordinator
      get custom_report_admission_processes_path
      expect(response.body).to include("create_form_condition(")
      expect(names_in_report).to eq(%w[Ana])
    end

    it "a secretaria monta o relatório sem o editor de condição" do
      sign_in @secretary
      get custom_report_admission_processes_path
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("create_form_condition(")
      expect(names_in_report).to eq(%w[Ana Bia])
    end
  end

  {
    "comitê" => :admission_committee, "seletor de ranking" => :ranking_machine,
    "configuração de ranking" => :ranking_config,
    "configuração de relatório" => :admission_report_config
  }.each do |label, factory|
    describe "cadastro de #{label}" do
      before(:each) do
        @current, @other = %w[Redes Banco].map do |value|
          Admissions::FormCondition.create!(condition(value).except("form_conditions"))
        end
        @record = FactoryBot.create(factory, form_condition: @current)
      end

      def path_to(action = nil)
        polymorphic_path([action, @record.model_name.singular_route_key.delete_prefix("admissions_").to_sym].compact,
          id: @record.id)
      end

      def new_form
        polymorphic_path([:new, @record.model_name.singular_route_key.delete_prefix("admissions_").to_sym])
      end

      def save_with(form_condition)
        put path_to, params: { record: { name: "Nome novo", form_condition: form_condition } }
        @record.reload
      end

      def values
        {
          "a condição escolhida" => @other.id.to_s,
          "o editor com outra condição" => condition("Banco").merge("id" => @other.id.to_s),
          "a opção Nenhuma" => ""
        }
      end

      # O que a tela mostra no campo da condição, sem o editor
      def shown_condition(body)
        expect(body).not_to include("create_form_condition(")
        expect(body).not_to match(/name="record\[form_condition\]\[/)
        Nokogiri::HTML(body).at_css("span.form_condition-input")&.text&.strip
      end

      it "a coordenação troca e remove a condição (controle)" do
        sign_in @coordinator
        expect(save_with(@other.id.to_s).form_condition).to eq(@other)
        expect(save_with("").form_condition).to be_nil
      end

      it "o administrador troca e remove a condição (controle)" do
        sign_in create_confirmed_user(
          [FactoryBot.create(:role_administrador)], "condition_admin@ic.uff.br", "Adm"
        )
        expect(save_with(@other.id.to_s).form_condition).to eq(@other)
        expect(save_with("").form_condition).to be_nil
      end

      ["a condição escolhida", "o editor com outra condição", "a opção Nenhuma"].each do |sent|
        it "a secretaria grava o nome, e a condição em vigor fica (enviada #{sent})" do
          sign_in @secretary
          save_with(values.fetch(sent))
          expect(@record.name).to eq("Nome novo")
          expect(@record.form_condition).to eq(@current)
          expect(@current.reload.value).to eq("Redes")
        end
      end

      it "a coordenação edita a condição no formulário (controle)" do
        sign_in @coordinator
        get path_to(:edit)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("create_form_condition(")
        get new_form
        expect(response.body).to include("create_form_condition(")
      end

      it "a secretaria vê a condição em vigor no formulário, só para leitura" do
        sign_in @secretary
        get path_to(:edit)
        expect(response).to have_http_status(:ok)
        expect(shown_condition(response.body)).to include("linha = Redes")
      end

      it "a tela de cadastro novo não oferece o editor de condição à secretaria" do
        sign_in @secretary
        get new_form
        expect(response).to have_http_status(:ok)
        expect(shown_condition(response.body)).to eq("-")
      end
    end
  end
end
