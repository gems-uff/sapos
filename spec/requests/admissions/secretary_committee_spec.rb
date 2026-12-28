# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O comitê é criado pela coordenação ou pelo administrador, com a condição dele
# (secretary_form_condition_spec.rb). A secretaria cuida do que muda a cada
# processo seletivo no comitê que já existe: o nome e os membros (issue #777).
#
# A recusa se julga pelo banco e pela exceção do cancancan, que fora de IP
# local sobe inteira (ver RouteProbe::REMOTE_ADDR).
RSpec.describe "Comitês para a secretaria", type: :request do
  COMMITTEE_KEEPERS = { "coordenação" => :role_coordenacao, "administrador" => :role_administrador }.freeze

  before(:each) do
    @member = create_confirmed_user([], "committee_member@ic.uff.br", "Membro Atual")
    @other = create_confirmed_user([], "committee_other@ic.uff.br", "Membro Novo")
    @committee = FactoryBot.create(:admission_committee, name: "Comitê")
    @row = FactoryBot.create(:admission_committee_member, admission_committee: @committee, user: @member)
  end

  def enter(role)
    sign_in create_confirmed_user([FactoryBot.create(role)], "#{role}@ic.uff.br", "Usuario")
  end

  def outcome(request)
    verb, path, params = instance_exec(&request)
    process(verb, path, params: params || {}, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR })
    :allowed
  rescue CanCan::AccessDenied
    :denied
  end

  def recorded
    [Admissions::AdmissionCommittee, Admissions::AdmissionCommitteeMember].map do |model|
      model.order(:id).map(&:attributes)
    end
  end

  # As linhas de membro como o formulário do comitê as envia
  def save_committee(name, members)
    patch admission_committee_path(@committee), params: { record: { name: name, members: { "0" => "" }.merge(members) } }
    expect(response).to redirect_to(admission_committees_path)
  end

  def link_actions
    get admission_committees_path
    expect(response).to have_http_status(:ok)
    links = Nokogiri::HTML(response.body).css(".active-scaffold a.as_action")
    %w[new edit duplicate destroy].select { |action| links.any? { |link| link["class"].split.include?(action) } }
  end

  forms = {
    "abre o formulário de comitê novo" => -> { [:get, new_admission_committee_path] },
    "abre o formulário de cópia" => -> { [:get, duplicate_admission_committee_path(@committee)] },
  }

  writes = {
    "cria comitê" => -> { [:post, admission_committees_path, { record: { name: "Outro" } }] },
    "copia o comitê" => -> { [:post, duplicate_admission_committee_path(@committee)] },
    "apaga o comitê" => -> { [:delete, admission_committee_path(@committee)] },
  }

  COMMITTEE_KEEPERS.each do |label, role|
    context "#{label} (controle)" do
      before(:each) { enter(role) }

      forms.each do |action, request|
        it action do
          expect(outcome(request)).to eq(:allowed)
          expect(response).to have_http_status(:ok)
        end
      end

      writes.each do |action, request|
        it action do
          expect { expect(outcome(request)).to eq(:allowed) }.to change { recorded.first.size }.by(action.start_with?("apaga") ? -1 : 1)
        end
      end

      it "tem na lista os links de novo, alterar, copiar e apagar" do
        expect(link_actions).to eq(%w[new edit duplicate destroy])
      end
    end
  end

  # O seletor da linha "Adicionar usuário"
  describe "escolha do usuário" do
    def options
      expect(outcome(-> { [:get, browse_users_path, { search: "Membro Novo" }] })).to eq(:allowed)
      expect(response).to have_http_status(:ok)
      Nokogiri::HTML(response.body).css("li.record").to_h { |item| [item["id"], item.text.squish] }
    end

    { "secretaria" => :role_secretaria }.merge(COMMITTEE_KEEPERS).each do |label, role|
      it "#{label} encontra o usuário pelo nome, e a resposta só traz o nome" do
        enter(role)
        expect(options).to eq({ "rs#{@other.id}" => "Membro Novo" })
        expect(response.body).not_to include(@other.email)
      end
    end

    { "professor" => :professor, "aluno" => :student }.each do |label, link|
      it "#{label} não usa o seletor" do
        sign_in create_confirmed_user([FactoryBot.create(:"role_#{label}")], "#{label}@ic.uff.br", "Usuario",
          link => FactoryBot.create(link))
        expect(outcome(-> { [:get, browse_users_path, { search: "Membro" }] })).to eq(:denied)
      end
    end

    it "a secretaria inclui no comitê o usuário que o seletor traz" do
      enter(:role_secretaria)
      # A linha nova do formulário, que aponta para o seletor
      get edit_associated_admission_committee_path(@committee, child_association: "members", format: :js), xhr: true
      expect(response).to have_http_status(:ok)
      expect(response.body).to include(browse_users_path)

      chosen = options.keys.first.delete_prefix("rs")
      save_committee("Comitê", { @row.id.to_s => { id: @row.id.to_s, user: @member.id.to_s }, "1700000000" => { user: chosen } })
      expect(@committee.reload.users).to contain_exactly(@member, @other)
    end

    screens = {
      "lista os usuários" => -> { [:get, users_path] },
      "abre a busca de usuários" => -> { [:get, show_search_users_path] },
      "vê a ficha do usuário" => -> { [:get, user_path(@other)] },
      "abre o cadastro de usuário novo" => -> { [:get, new_user_path] },
      "abre a edição do usuário" => -> { [:get, edit_user_path(@other)] },
      "altera o usuário" => -> { [:patch, user_path(@other), { record: { name: "Trocado" } }] },
      "apaga o usuário" => -> { [:delete, user_path(@other)] },
    }

    screens.each do |action, request|
      it "a secretaria não #{action}" do
        enter(:role_secretaria)
        expect { expect(outcome(request)).to eq(:denied) }.not_to change { User.order(:id).pluck(:id, :name) }
      end
    end

    it "a secretaria não tem Usuários no menu" do
      enter(:role_secretaria)
      get admission_committees_path
      expect(Nokogiri::HTML(response.body).css("a[href='#{users_path}']")).to be_empty
    end
  end

  context "secretaria" do
    before(:each) { enter(:role_secretaria) }

    forms.each do |action, request|
      it "não #{action}" do
        expect(outcome(request)).to eq(:denied)
      end
    end

    writes.each do |action, request|
      it "não #{action}" do
        expect { expect(outcome(request)).to eq(:denied) }.not_to change { recorded }
      end
    end

    it "tem na lista só o link de alterar" do
      expect(link_actions).to eq(%w[edit])
    end

    it "não cria comitê pelo cadastro de membro" do
      expect do
        post admission_committee_members_path, params: {
          record: { admission_committee: { name: "Outro" }, user: @other.id.to_s }
        }
      end.not_to change { recorded }
    end

    it "vê o comitê e abre o formulário dele, com os membros" do
      get admission_committee_path(@committee)
      expect(response).to have_http_status(:ok)
      get edit_admission_committee_path(@committee)
      expect(response).to have_http_status(:ok)
      form = Nokogiri::HTML(response.body)
      expect(form.at_css("input[name='record[name]']")["value"]).to eq("Comitê")
      member = form.at_css("input[name='record[members][#{@row.id}][user]']")
      expect(JSON.parse(member["data-rs-options"])).to eq({ "id" => @member.id, "label" => "Membro Atual" })
    end

    it "altera o nome e inclui e remove membro" do
      save_committee("Comitê novo", {
        @row.id.to_s => { id: @row.id.to_s, user: @member.id.to_s }, "1700000000" => { user: @other.id.to_s }
      })
      expect(@committee.reload.name).to eq("Comitê novo")
      expect(@committee.users).to contain_exactly(@member, @other)

      added = @committee.members.find_by!(user: @other)
      save_committee("Comitê novo", { added.id.to_s => { id: added.id.to_s, user: @other.id.to_s } })
      expect(@committee.reload.users).to contain_exactly(@other)
    end
  end
end
