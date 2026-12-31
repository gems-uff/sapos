# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# As opções de um campo de formulário podem vir de uma consulta. Quem a escreve
# é quem escreve as consultas do sistema, o administrador
# (spec/requests/queries_access_spec.rb). A coordenação cuida do resto do campo
# e do formulário, e a consulta gravada roda para todos.
#
# Spec de requisição porque a regra pergunta quem faz a requisição: fora de uma
# ela não se aplica, e o spec do modelo não a alcança.
RSpec.describe "Opções por SQL do campo de formulário", type: :request do
  include_context "consulta somente-leitura na conexao do teste"

  countries_sql = "SELECT name, name FROM countries ORDER BY name"
  countries = { "values_use_sql" => true, "values_sql" => countries_sql }
  other_sql = "SELECT name, id FROM countries"
  others = { "values_use_sql" => true, "values_sql" => other_sql }
  statuses = { "statuses_use_sql" => true, "statuses_sql" => other_sql }

  before(:each) do
    @country = FactoryBot.create(:country, name: "País da Consulta")
    @template = FactoryBot.create(:form_template, name: "Formulário")
    @plain = field("Fixo", { "values" => ["Opção fixa"] })
    @with_sql = field("Com consulta", countries)
    @admin, @coordinator = { administrador: "adm", coordenacao: "coord" }.map do |role, login|
      create_confirmed_user([FactoryBot.create(:"role_#{role}")], "#{login}.opcoes@ic.uff.br", "Usuario")
    end
  end

  define_method(:field) do |name, configuration, field_type = Admissions::FormField::SELECT|
    FactoryBot.create(:form_field, form_template: @template, name: name, field_type: field_type,
      configuration: JSON.dump(configuration), order: @template.fields.count + 1)
  end

  def row(name, configuration, field_type = Admissions::FormField::SELECT, **attributes)
    { name: name, field_type: field_type, order: "9", configuration: JSON.dump(configuration) }.merge(attributes)
  end

  # O formulário do modelo manda todas as linhas; a que falta seria excluída
  def save_template(rows, name: "Formulário novo")
    kept = @template.fields.to_h do |saved|
      [saved.id.to_s, { id: saved.id.to_s, name: saved.name, field_type: saved.field_type,
        order: saved.order.to_s, configuration: saved.configuration }]
    end
    patch form_template_path(@template), params: {
      record: { name: name, fields: { "0" => "" }.merge(kept).merge(rows) }
    }
  end

  def recorded
    [Admissions::FormTemplate, Admissions::FormField].map { |model| model.order(:id).map(&:attributes) }
  end

  def refusal(name)
    I18n.t("activerecord.errors.models.admissions/form_field.sql_options_not_allowed", name: name)
  end

  # Recusado inteiro, e antes de a consulta enviada rodar
  define_method(:expect_refused) do |name, &save|
    ran = []
    allow(Query).to receive(:run_read_only_query) { |sql| ran << sql and { rows: [] } }
    expect(&save).not_to change { recorded }
    expect(ran).not_to include(other_sql)
    expect(response).to have_http_status(:ok)
    expect(CGI.unescapeHTML(response.body)).to include(refusal(name))
  end

  def preview_options
    get preview_form_template_path(@template)
    expect(response).to have_http_status(:ok)
    Nokogiri::HTML(response.body).css("select option").map(&:text)
  end

  by_type = {
    "seleção" => [Admissions::FormField::SELECT, others],
    "opção única" => [Admissions::FormField::RADIO, others],
    "múltipla escolha" => [Admissions::FormField::COLLECTION_CHECKBOX, others],
    "múltipla escolha, nas opções selecionadas" => [
      Admissions::FormField::COLLECTION_CHECKBOX,
      { "values" => ["A"], "default_values_use_sql" => true, "default_values_sql" => other_sql }
    ],
    "formação, nos níveis" => [Admissions::FormField::SCHOLARITY, others.merge("statuses" => ["A"])],
    "formação, nas situações" => [Admissions::FormField::SCHOLARITY, statuses.merge("values" => ["A"])],
    "formação do aluno" => [
      Admissions::FormField::STUDENT_FIELD, { "field" => "special_majors" }.merge(others, statuses)
    ],
    "arquivo, nas extensões" => [Admissions::FormField::FILE, others],
  }

  by_type.each do |label, (field_type, configuration)|
    it "só o administrador escreve a consulta de um campo de #{label}" do
      sign_in @coordinator
      expect_refused("Novo") { save_template({ "1700000000" => row("Novo", configuration, field_type) }) }
    end

    it "o administrador escreve a consulta de um campo de #{label} (controle)" do
      sign_in @admin
      save_template({ "1700000000" => row("Novo", configuration, field_type) })
      expect(JSON.parse(@template.fields.find_by!(name: "Novo").configuration)).to eq(configuration)
    end
  end

  describe "campo que já existe" do
    # O que cada um manda para o campo, e em qual deles
    changes = {
      "ligar a consulta" => [:@plain, { "values" => ["Opção fixa"] }.merge(others)],
      "deixar o texto da consulta com a opção desligada" => [
        :@plain, { "values" => ["Opção fixa"], "values_use_sql" => false, "values_sql" => other_sql }
      ],
      "trocar o texto da consulta" => [:@with_sql, others],
      "desligar a consulta" => [:@with_sql, countries.merge("values_use_sql" => false, "values" => ["A"])],
      "tirar a consulta" => [:@with_sql, { "values" => ["A"] }],
    }

    changes.each do |label, (target, configuration)|
      it "a coordenação não pode #{label}" do
        saved = instance_variable_get(target)
        sign_in @coordinator
        expect_refused(saved.name) do
          save_template({ saved.id.to_s => row(saved.name, configuration, id: saved.id.to_s) })
        end
      end

      it "o administrador pode #{label} (controle)" do
        saved = instance_variable_get(target)
        sign_in @admin
        save_template({ saved.id.to_s => row(saved.name, configuration, id: saved.id.to_s) })
        expect(saved.reload.config_hash).to eq(configuration)
      end
    end

    it "a coordenação altera o resto do campo que tem consulta, e do formulário" do
      sign_in @coordinator
      save_template({ @with_sql.id.to_s => row("Rótulo novo", countries.merge("required" => true),
        id: @with_sql.id.to_s, order: "7", description: "Ajuda") })

      expect(@template.reload.name).to eq("Formulário novo")
      expect(@with_sql.reload).to have_attributes(name: "Rótulo novo", order: 7, description: "Ajuda",
        config_hash: countries.merge("required" => true))
      expect(preview_options).to include("País da Consulta")
    end

    it "a coordenação grava o campo sem consulta, com a opção vazia ou desligada" do
      sign_in @coordinator
      [{ "values_use_sql" => false }, { "values_use_sql" => false, "values_sql" => "" }].each do |blank|
        configuration = { "values" => ["Outra opção"] }.merge(blank)
        save_template({ @plain.id.to_s => row("Fixo", configuration, id: @plain.id.to_s) })
        expect(@plain.reload.config_hash).to eq(configuration)
      end
    end
  end

  describe "outros caminhos de gravação" do
    it "modelo de formulário novo" do
      sign_in @coordinator
      expect_refused("Novo") do
        post form_templates_path, params: { record: {
          name: "Outro", template_type: Admissions::FormTemplate::ADMISSION_FORM,
          fields: { "1700000000" => row("Novo", others) }
        } }
      end
    end

    it "modelo de consolidação" do
      sign_in @coordinator
      configuration = { "code" => "1", "template_type" => "Liquid" }.merge(others)
      expect_refused("Novo") do
        post consolidation_templates_path, params: { record: {
          name: "Outro", template_type: Admissions::FormTemplate::CONSOLIDATION_FORM,
          fields: { "1700000000" => row("Novo", configuration, Admissions::FormField::CODE) }
        } }
      end
    end

    it "cadastro de campo" do
      sign_in @coordinator
      expect_refused("Novo") do
        post form_fields_path, params: { record: row("Novo", others, form_template: @template.id.to_s) }
      end
      expect_refused("Com consulta") do
        patch form_field_path(@with_sql), params: { record: { configuration: JSON.dump(others) } }
      end

      sign_in @admin
      patch form_field_path(@with_sql), params: { record: { configuration: JSON.dump(others) } }
      expect(@with_sql.reload.config_hash).to eq(others)
    end

    # O campo pedido de novo pela tela não é gravado, e a consulta que ele traz
    # também não roda
    it "campo que se atualiza no formulário" do
      sign_in @coordinator
      expect(Query).not_to receive(:run_read_only_query)
      expect do
        post render_field_form_fields_path, params: {
          column: "field_type", value: Admissions::FormField::SELECT, record: row("Novo", others)
        }, xhr: true
      end.not_to change { recorded }
      expect(response).to have_http_status(:ok)
    end
  end

  describe "cópia do modelo que tem consulta" do
    def copied_configurations
      copy = Admissions::FormTemplate.order(:id).last
      expect(copy).not_to eq(@template)
      copy.fields.order(:order).map(&:config_hash)
    end

    # As linhas da cópia como o formulário aberto por ela as mostra
    def copy_form
      get duplicate_form_template_path(@template)
      expect(response).to have_http_status(:ok)
      fields = Nokogiri::HTML(response.body).css("form.create").css("input[name], select[name], textarea[name]")
      pairs = fields.filter_map do |input|
        next if input["type"] == "submit"

        value = input.name == "select" ? input.at_css("option[selected]")&.[]("value") : input["value"] || input.text
        [input["name"], value.to_s]
      end
      Rack::Utils.parse_nested_query(URI.encode_www_form(pairs)).fetch("record")
    end

    it "a coordenação grava a cópia aberta no formulário, com a consulta" do
      sign_in @coordinator
      record = copy_form
      post form_templates_path, params: { record: record.merge("name" => "Cópia") }

      expect(copied_configurations).to eq([{ "values" => ["Opção fixa"] }, countries])
    end

    it "a coordenação não troca a consulta na cópia" do
      sign_in @coordinator
      record = copy_form
      line = record["fields"].values.grep(Hash).find { |attributes| attributes["name"] == "Com consulta" }
      line["configuration"] = JSON.dump(others)

      expect_refused("Com consulta") { post form_templates_path, params: { record: record.merge("name" => "Cópia") } }
    end

    it "a coordenação grava a cópia direto, com a consulta" do
      sign_in @coordinator
      post duplicate_form_template_path(@template)

      expect(copied_configurations).to eq([{ "values" => ["Opção fixa"] }, countries])
    end
  end

  describe "a consulta gravada roda para todos" do
    it "na prévia da coordenação e do administrador" do
      [@coordinator, @admin].each do |user|
        sign_in user
        expect(preview_options).to include("País da Consulta", "Opção fixa")
      end
    end

    it "na página do candidato" do
      process = FactoryBot.create(:admission_process, form_template: @template, simple_url: "opcoes-por-consulta",
        start_date: Date.current - 1.day, end_date: Date.current + 5.days)
      application = create_application(process, name: "Candidata", filled: false)

      enter_application(application)
      get edit_admission_apply_path(admission_id: process.simple_id, id: application.token)
      expect(response).to have_http_status(:ok)
      expect(Nokogiri::HTML(response.body).css("select option").map(&:text)).to include("País da Consulta")
    end
  end

  it "a tela oferece a consulta ao administrador, e a mostra só para leitura à coordenação" do
    { @admin => false, @coordinator => true }.each do |user, readonly|
      sign_in user
      get edit_form_template_path(@template)
      expect(response).to have_http_status(:ok)
      expect(response.body.scan(/sql_readonly: (true|false)/).flatten.uniq).to eq([readonly.to_s])
    end
  end
end
