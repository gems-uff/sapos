# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Os modelos das mensagens de conta (devise:*) sao so do administrador: o corpo
# deles leva o link que da acesso a conta, e desabilitado o modelo cala a
# recuperacao de senha e os avisos. A coordenacao gere os demais, e nao alcanca
# os de conta nem renomeando um modelo comum para o prefixo.
#
# Cada recusa se julga pelo banco. O administrador e o controle de que o mesmo
# envio grava, e o modelo comum, o de que a coordenacao continua gravando.
RSpec.describe "Modelos de e-mail de conta", type: :request do
  let(:conta) { "devise:reset_password_instructions" }
  let(:comum) { "advisements:email_to_advisor" }
  let(:aviso) do
    CGI.escapeHTML(I18n.t("activerecord.errors.models.email_template.attributes.name.account_template"))
  end

  before(:each) do
    @papel = %i[administrador coordenacao secretaria].index_with { |nome| FactoryBot.create(:"role_#{nome}") }
    @usuario = @papel.to_h do |nome, papel|
      [nome, create_confirmed_user([papel], "#{nome}@modelos.test", nome.to_s)]
    end
    @de_conta = modelo(conta)
    @de_comum = modelo(comum)
  end

  after(:each) { ActionMailer::Base.deliveries.clear }

  def modelo(nome, **atributos)
    EmailTemplate.create!(
      name: nome, template_type: "Liquid", enabled: true,
      to: "a@modelos.test", subject: "Assunto", body: "Corpo de #{nome}", **atributos
    )
  end

  # A recusa sai como AccessDenied, RecordNotAllowed, RecordNotFound ou erro no
  # formulario, conforme a acao; o que se confere e o que ficou no banco.
  def tentar
    yield
  rescue CanCan::AccessDenied, ActiveScaffold::RecordNotAllowed, ActiveRecord::RecordNotFound
    nil
  end

  def criar(nome)
    tentar do
      post email_templates_path, params: { record: {
        name: nome, to: "b@modelos.test", subject: "S", body: "B", enabled: "1"
      } }
    end
  end

  def editar(registro, **atributos)
    tentar do
      put email_template_path(registro), params: { record: {
        name: registro.name, to: registro.to, subject: registro.subject,
        body: registro.body, enabled: "1", **atributos
      } }
    end
  end

  def guardado(registro)
    EmailTemplate.find_by(id: registro.id)&.attributes&.slice("name", "to", "subject", "body", "enabled")
  end

  describe "a coordenacao" do
    before(:each) { sign_in @usuario[:coordenacao] }

    {
      "nao edita" => { body: "http://fora.test/?{{ edit_password_link }}" },
      "nao desabilita" => { enabled: "0" },
      "nao renomeia" => { name: "outro" }
    }.each do |recusa, envio|
      it "#{recusa} o modelo de conta" do
        antes = guardado(@de_conta)

        editar(@de_conta, **envio)

        expect(guardado(@de_conta)).to eq(antes)
      end
    end

    it "nao apaga o modelo de conta" do
      tentar { delete email_template_path(@de_conta) }

      expect(guardado(@de_conta)).to be_present
    end

    ["devise:password_change", "Devise:unlock_instructions"].each do |nome|
      it "nao cria #{nome}, e o formulario diz por que" do
        expect { criar(nome) }.not_to change(EmailTemplate, :count)
        expect(response.body).to include(aviso)
      end
    end

    it "nao renomeia um modelo comum para o prefixo, e o formulario diz por que" do
      editar(@de_comum, name: "devise:password_change")

      expect(guardado(@de_comum)["name"]).to eq(comum)
      expect(response.body).to include(aviso)
    end

    it "nao le o modelo de conta na lista, na ficha nem na edicao" do
      get email_templates_path
      expect(response.body).to include(comum)
      expect(response.body).not_to include(conta)

      [email_template_path(@de_conta), edit_email_template_path(@de_conta)].each do |caminho|
        corpo = tentar { get(caminho) && response.body }
        expect(corpo.to_s).not_to include("Corpo de #{conta}")
      end
    end

    it "carrega o texto padrao do modelo de conta, nao o gravado" do
      get builtin_email_templates_path(name: conta, format: :json)

      expect(response.parsed_body["body"]).to include("{{ edit_password_link }}")
      expect(response.parsed_body["body"]).not_to include("Corpo de")
    end

    it "nao recebe os modelos de conta na lista de modelos internos do formulario" do
      get new_email_template_path

      opcoes = Nokogiri::HTML(response.body).css(".select_builtin_options option").filter_map { |opcao| opcao["value"] }
      expect(opcoes).to match_array(EmailTemplate::BUILTIN_TEMPLATES.keys.grep_v(/\Adevise:/))
    end

    it "controle: cria, le, edita, renomeia, desabilita e apaga os demais" do
      expect { criar("deferrals:email_to_student") }.to change(EmailTemplate, :count).by(1)

      [email_template_path(@de_comum), edit_email_template_path(@de_comum)].each do |caminho|
        get caminho
        expect(response.body).to include("Corpo de #{comum}")
      end
      get builtin_email_templates_path(name: comum, format: :json)
      expect(response.parsed_body["body"]).to eq("Corpo de #{comum}")

      editar(@de_comum, name: "accomplishments:email_to_student", body: "Outro", enabled: "0")
      expect(guardado(@de_comum)).to include(
        "name" => "accomplishments:email_to_student", "body" => "Outro", "enabled" => false
      )

      delete email_template_path(@de_comum)
      expect(guardado(@de_comum)).to be_nil
    end

    # Modelo sem nome e aceito pela validacao: a condicao sobre o nome nao pode
    # escondê-lo.
    it "controle: continua vendo o modelo sem nome" do
      sem_nome = modelo(nil, subject: "Sem nome")

      get email_templates_path

      expect(response.body).to include("as_email_templates-list-#{sem_nome.id}-row")
    end
  end

  describe "o administrador" do
    before(:each) { sign_in @usuario[:administrador] }

    it "controle: cria, le, edita, renomeia, desabilita e apaga o modelo de conta" do
      expect { criar("devise:password_change") }.to change(EmailTemplate, :count).by(1)

      get email_templates_path
      expect(response.body).to include(conta)
      get edit_email_template_path(@de_conta)
      expect(response.body).to include("Corpo de #{conta}")
      get builtin_email_templates_path(name: conta, format: :json)
      expect(response.parsed_body["body"]).to eq("Corpo de #{conta}")

      editar(@de_conta, body: "Outro", enabled: "0")
      expect(guardado(@de_conta)).to include("body" => "Outro", "enabled" => false)
      editar(@de_comum, name: "devise:unlock_instructions")
      expect(guardado(@de_comum)["name"]).to eq("devise:unlock_instructions")

      delete email_template_path(@de_conta)
      expect(guardado(@de_conta)).to be_nil
    end

    it "controle: recebe todos os modelos internos no formulario" do
      get new_email_template_path

      opcoes = Nokogiri::HTML(response.body).css(".select_builtin_options option").filter_map { |opcao| opcao["value"] }
      expect(opcoes).to match_array(EmailTemplate::BUILTIN_TEMPLATES.keys)
    end
  end

  it "a secretaria continua sem alcancar modelo nenhum" do
    sign_in @usuario[:secretaria]

    expect {
      criar("devise:password_change")
      criar("deferrals:email_to_student")
      tentar { delete email_template_path(@de_conta) }
      tentar { delete email_template_path(@de_comum) }
    }.not_to change(EmailTemplate, :count)
    expect(tentar { get(email_templates_path) && response.body }.to_s).not_to include(comum)
  end

  # O modelo que a coordenacao gravou antes da regra segue valendo.
  it "o modelo de conta ja gravado continua em uso" do
    @de_conta.update!(subject: "Assunto gravado")
    ActionMailer::Base.deliveries.clear

    post user_password_path, params: { user: { email: "administrador@modelos.test" } }

    expect(ActionMailer::Base.deliveries.map { |mail| [mail.to, mail.subject] }).to eq(
      [[["administrador@modelos.test"], "Assunto gravado"]]
    )
  end

  # A collation de MariaDB iguala nomes que o Ruby distingue (acento, caractere
  # sem peso): o modelo de conta e so o de nome exato, senao um nome parecido,
  # que a coordenacao pode gravar, ocuparia o lugar dele. Em SQLite este exemplo
  # passa sem a regra.
  it "nome que so a collation iguala nao vale como modelo de conta" do
    @de_conta.destroy!
    modelo("dévise:reset_password_instructions", enabled: false)
    ActionMailer::Base.deliveries.clear

    post user_password_path, params: { user: { email: "administrador@modelos.test" } }

    expect(ActionMailer::Base.deliveries.map(&:to)).to eq([["administrador@modelos.test"]])
  end
end
