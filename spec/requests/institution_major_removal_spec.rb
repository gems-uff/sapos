# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O campo de cursos da instituição grava a associação inteira: o curso que não
# vem no envio sairia dela com a chave nula, e curso sem instituição derruba as
# telas que mostram o rótulo dele. O envio que tira curso é recusado; a
# instituição do curso muda no cadastro dele.
RSpec.describe "Curso tirado no formulário da instituição", type: :request do
  let(:refusal) { "Não é possível tirar o curso Computação da instituição" }

  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_secretaria)], "sec.inst@ic.uff.br", "Sec")
    @institution = FactoryBot.create(:institution, name: "Instituição")
    @computing, @physics = ["Computação", "Física"].map do |name|
      FactoryBot.create(:major, name: name, institution: @institution)
    end
  end

  # O vazio é o campo oculto que o seletor manda para a associação poder
  # esvaziar.
  def save_institution(name, *majors)
    put institution_path(@institution), params: { record: { name: name, majors: ["", *majors.map { |m| m.id.to_s }] } }
  end

  def expect_unchanged
    expect(@institution.reload.name).to eq("Instituição")
    expect(@institution.majors).to contain_exactly(@computing, @physics)
  end

  it "grava a instituição sem mexer nos cursos (controle)" do
    save_institution("Nome Novo", @computing, @physics)

    expect(@institution.reload.name).to eq("Nome Novo")
    expect(@institution.majors).to contain_exactly(@computing, @physics)
  end

  it "acrescenta um curso (controle)" do
    added = FactoryBot.create(:major, name: "Química")
    save_institution("Nome Novo", @computing, @physics, added)

    expect(@institution.reload.name).to eq("Nome Novo")
    expect(@institution.majors).to contain_exactly(@computing, @physics, added)
  end

  it "recusa o envio inteiro, e a lista de cursos segue abrindo" do
    save_institution("Nome Novo", @physics)

    expect_unchanged
    expect(response.body).to include(refusal, "edite o curso no menu Formação, em Cursos")
    get majors_path, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
    expect(response).to have_http_status(:ok)
  end

  it "recusa tirar todos" do
    save_institution("Nome Novo")

    expect_unchanged
    expect(response.body).to include(refusal)
  end

  it "não transfere o curso acrescentado no envio que tira outro, e devolve os três ao formulário" do
    added = FactoryBot.create(:major, name: "Química")
    owner = added.institution
    save_institution("Nome Novo", @physics, added)

    expect_unchanged
    expect(added.reload.institution).to eq(owner)
    field = Nokogiri::HTML(response.body).at_css("input.recordselect[name='record[majors][]']")
    shown = JSON.parse(field["data-rs-options"])["current"].map { |major| major["id"] }
    expect(shown).to contain_exactly(@computing.id, @physics.id, added.id)
  end

  it "fora do formulário, a associação também não solta o curso" do
    @institution.majors.delete(@computing)

    expect(@computing.reload.institution).to eq(@institution)
    expect(@institution).not_to be_valid
  end
end
