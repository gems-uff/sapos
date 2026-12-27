# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O active_scaffold lê params[:record] sem conferir se veio
# (ActiveScaffold::AttributeParams). O envio da edição sem o conjunto `record`
# para num NoMethodError, em qualquer scaffold que edite. Os exemplos não
# escolhem a resposta: cobram só que não seja erro interno, e que o registro
# fique como estava. O 400 (ActionController::ParameterMissing) também serve.
RSpec.describe "Edição de scaffold enviada sem record", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.sem.record@ic.uff.br", "Adm")
  end

  # O status que o usuário recebe. Fora do IP local o better_errors não age (ver
  # RouteProbe::REMOTE_ADDR) e a exceção sobe até o exemplo: a que o Rails
  # responde com 400 conta como 400, e a não tratada segue subindo.
  def status_of(verb, path, xhr: false)
    process verb, path, xhr: xhr, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
    response.status
  rescue ActionController::ParameterMissing, ActionController::BadRequest
    400
  end

  {
    "país" => [:country, "/countries"],
    "aluno" => [:student, "/students"],
    "professor" => [:professor, "/professors"],
  }.each do |label, (factory, path)|
    describe label do
      before(:each) { @record = FactoryBot.create(factory, name: "Nome Antigo") }

      it "grava o envio com record (controle)" do
        patch "#{path}/#{@record.id}", params: { record: { name: "Nome Novo" } }
        expect(response).to have_http_status(:found)
        expect(@record.reload.name).to eq("Nome Novo")
      end

      { "PATCH" => [:patch, false], "PATCH em JS" => [:patch, true], "PUT" => [:put, false] }
        .each do |sending, (verb, xhr)|
        it "não responde erro interno ao #{sending} sem record", pending: "issue #826" do
          expect(status_of(verb, "#{path}/#{@record.id}", xhr: xhr)).to be < 500
          expect(@record.reload.name).to eq("Nome Antigo")
        end
      end
    end
  end
end
