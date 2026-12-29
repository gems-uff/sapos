# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O formulário de scaffold manda os campos no conjunto `record`. O envio sem
# ele, ou com outra coisa no lugar dele, vem de pedido montado fora das telas e
# de uma tela só: a da condição de formulário, com o modo "Nenhuma". Responde
# 400, e nada é gravado
# (config/initializers/active_scaffold_record_param.rb). A exceção que
# escapasse do controller viraria e-mail de erro; por isso ela aqui não é
# resgatada, e derruba o exemplo.
RSpec.describe "Envio de scaffold sem o conjunto record", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.sem.record@ic.uff.br", "Adm")
  end

  # Fora do IP local o better_errors não age (ver RouteProbe::REMOTE_ADDR).
  def send_form(verb, path, params, xhr: false)
    process verb, path, params: params, xhr: xhr, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
    response.status
  end

  without_record = {
    "sem parâmetro nenhum" => {},
    "com texto em record" => { record: "abc" },
    "com record em branco" => { record: "" },
    "com uma lista em record" => { record: ["x"] },
  }
  sendings = { "em HTML" => false, "em JS" => true }

  {
    "país" => [Country, "/countries", {}],
    "aluno" => [Student, "/students", { cpf: "111.111.111-11" }],
    "professor" => [Professor, "/professors", { cpf: "111.111.111-11" }],
  }.each do |label, (model, path, required)|
    describe label do
      describe "na edição" do
        before(:each) { @record = FactoryBot.create(model.name.underscore, name: "Nome Antigo") }

        it "grava o envio com record (controle)" do
          expect(send_form(:patch, "#{path}/#{@record.id}", { record: { name: "Nome Novo" } })).to eq(302)
          expect(@record.reload.name).to eq("Nome Novo")
        end

        without_record.each do |content, params|
          sendings.each do |format, xhr|
            it "recusa o PATCH #{content}, #{format}" do
              expect(send_form(:patch, "#{path}/#{@record.id}", params, xhr: xhr)).to eq(400)
              expect(@record.reload.name).to eq("Nome Antigo")
            end
          end
        end

        it "recusa o PUT sem record" do
          expect(send_form(:put, "#{path}/#{@record.id}", {})).to eq(400)
          expect(@record.reload.name).to eq("Nome Antigo")
        end
      end

      describe "na criação" do
        it "grava o envio com record (controle)" do
          expect { expect(send_form(:post, path, { record: { name: "Nome Novo", **required } })).to eq(302) }
            .to change { model.where(name: "Nome Novo").count }.by(1)
        end

        without_record.each do |content, params|
          sendings.each do |format, xhr|
            it "recusa o POST #{content}, #{format}" do
              expect { expect(send_form(:post, path, params, xhr: xhr)).to eq(400) }
                .not_to change(model, :count)
            end
          end
        end
      end
    end
  end

  # A recusa não vira e-mail de erro: o log é o único rastro dela. A linha diz
  # onde e por quê, sem nada do que foi enviado, que pode ter dado pessoal.
  describe "no log" do
    before(:each) do
      @warnings = []
      allow(Rails.logger).to receive(:warn) { |text = nil, &block| @warnings << (text || block&.call).to_s }
      @country = FactoryBot.create(:country)
    end

    it "deixa um aviso com a tela, a ação e o motivo, sem o que foi enviado" do
      send_form(:patch, "/countries/#{@country.id}", { record: "conteudo enviado" })
      send_form(:post, "/countries", { record: ["conteudo enviado"] }, xhr: true)

      expect(@warnings).to eq([
        "Envio recusado com 400 em countries#update: record ausente ou fora do formato",
        "Envio recusado com 400 em countries#create: record ausente ou fora do formato",
      ])
    end

    it "não deixa aviso no envio com record (controle)" do
      send_form(:patch, "/countries/#{@country.id}", { record: { name: "Nome Novo" } })

      expect(@country.reload.name).to eq("Nome Novo")
      expect(@warnings).to be_empty
    end
  end

  # É o envio da opção "Nenhuma" do formulário da condição, que as listas de
  # comitês, fases, máquinas e configurações de ranking e configurações de
  # relatório abrem: o form_condition_widget.js troca os campos por um `record`
  # em branco. O exemplo fixa o que acontece hoje; o tratamento da opção espera
  # decisão do mantenedor.
  describe "condição de formulário" do
    it "recusa a criação e a edição com o modo Nenhuma, sem gravar" do
      condition = FactoryBot.create(:form_condition, mode: Admissions::FormCondition::OR)
      before = condition.reload.attributes

      expect { expect(send_form(:post, "/form_conditions", { record: "" }, xhr: true)).to eq(400) }
        .not_to change(Admissions::FormCondition, :count)
      expect(send_form(:patch, "/form_conditions/#{condition.id}", { record: "" }, xhr: true)).to eq(400)
      expect(condition.reload.attributes).to eq(before)
    end
  end
end
