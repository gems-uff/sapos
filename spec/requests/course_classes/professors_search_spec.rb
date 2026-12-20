# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# The search filters course classes, not the professors displayed for each one.
# The control case without a search ensures the complete professor list renders.
require "rails_helper"

RSpec.describe "Turmas: busca por professor", type: :request do
  before(:each) do
    @professor = FactoryBot.create(:professor, name: "Professor buscado")
    @colleague = FactoryBot.create(:professor, name: "Professor colega")
    other_professor = FactoryBot.create(:professor, name: "Professor de controle")
    @course_class = FactoryBot.create(
      :course_class, professors: [@professor, @colleague]
    )
    @other_course_class = FactoryBot.create(
      :course_class, professors: [other_professor]
    )
    sign_in create_confirmed_user(
      [FactoryBot.create(:role_administrador)], "admin.turmas@example.com"
    )
  end

  it "controle: sem busca, a turma mostra os dois professores" do
    get course_classes_path

    expect(response).to have_http_status(:ok)
    rows = Nokogiri::HTML(response.body).css("tr.record[data-refresh]")
    row = rows.find { |item| item["data-refresh"].to_i == @course_class.id }
    expect(row).to be_present
    expect(row.text).to include(@professor.name, @colleague.name)
  end

  it "filtra as turmas sem ocultar os colegas da turma" do
    get course_classes_path,
      params: { search: { professors: @professor.name } }

    expect(response).to have_http_status(:ok)

    rows = Nokogiri::HTML(response.body).css("tr.record[data-refresh]")
    ids = rows.map { |row| row["data-refresh"].to_i }
    expect(ids).to contain_exactly(@course_class.id)

    row = rows.find { |item| item["data-refresh"].to_i == @course_class.id }
    expect(row.text).to include(@professor.name, @colleague.name)
  end
end
