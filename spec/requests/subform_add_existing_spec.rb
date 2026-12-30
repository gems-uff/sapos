# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O active_scaffold põe no rodapé do subformulário o "Adicionar Existente"
# quando há no banco linha com a chave do pai nula (allow_add_existing, ligado
# em toda coluna). No SAPOS linha assim só vem de dado antigo. O link derruba o
# formulário, quando o seletor do cadastro não tem rota ou o rótulo da linha usa
# o pai, ou abre um seletor com as linhas dos outros registros, e escolher uma a
# tira do dono.
RSpec.describe "Adicionar Existente nos subformulários", type: :request do
  before(:each) do
    sign_in create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.existente@ic.uff.br", "Adm")
  end

  # Os subformulários cuja chave do pai aceita nulo e que mostram o link quando
  # há linha órfã. Afiliações e áreas de pesquisa do professor são da issue #820
  # (affiliation_browse_spec.rb).
  #
  # Endereço da lista, factory do pai, associação do subformulário, factory da
  # linha, e se o formulário de criação também a traz.
  subforms = [
    ["/professors", :professor, :advisement_authorizations, :advisement_authorization, true],
    ["/levels", :level, :advisement_authorizations, :advisement_authorization, true],
    ["/courses", :course, :course_research_areas, :course_research_area, true],
    ["/course_classes", :course_class, :allocations, :allocation, true],
    ["/course_classes", :course_class, :class_enrollments, :class_enrollment, false],
    ["/enrollments", :enrollment, :thesis_defense_committee_participations,
     :thesis_defense_committee_participation, true],
    ["/enrollments", :enrollment, :enrollment_holds, :enrollment_hold, true],
    ["/enrollments", :enrollment, :dismissal, :dismissal, true],
    ["/enrollments", :enrollment, :deferrals, :deferral, false],
    ["/phases", :phase, :phase_durations, :phase_duration, true],
    ["/admission_phases", :admission_phase, :admission_phase_committees, :admission_phase_committee, true],
    ["/admission_processes", :admission_process, :phases, :admission_process_phase, true],
    ["/admission_processes", :admission_process, :rankings, :admission_process_ranking, true],
    ["/admission_report_configs", :admission_report_config, :groups, :admission_report_group, true],
    ["/admission_report_groups", :admission_report_group, :columns, :admission_report_column, true],
    ["/ranking_configs", :ranking_config, :ranking_groups, :ranking_group, true],
    ["/ranking_configs", :ranking_config, :ranking_processes, :ranking_process, true],
    ["/consolidation_templates", :consolidation_template, :fields, :form_field, true],
  ]

  def create_parent(factory)
    return FactoryBot.create(factory) unless factory == :consolidation_template

    FactoryBot.create(:form_template, template_type: Admissions::FormTemplate::CONSOLIDATION_FORM)
  end

  # Se o formulário oferece linha existente no subformulário da associação, pelo
  # link do seletor ou pelo select com as órfãs: os dois levam o mesmo endereço.
  def offers_existing?(association)
    CGI.unescapeHTML(response.body).gsub(/\\+u0026/, "&")
      .match?(/associated_id=--ID--&child_association=#{association}\b/)
  end

  def expect_only_new_rows(path, association)
    get path, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
    expect(response).to have_http_status(:ok)
    new_rows = Nokogiri::HTML(response.body).css(".footer a[href*='edit_associated?child_association=#{association}']")
    expect(new_rows.size).to eq(1)
    expect(offers_existing?(association)).to be(false)
  end

  # Sem validação, como a linha antiga que está no banco.
  def orphan(factory, parent_class, association)
    row = FactoryBot.create(factory)
    row.update_column(parent_class.reflect_on_association(association).foreign_key, nil)
  end

  subforms.each do |path, factory, association, row, on_new|
    describe "#{association} em #{path}" do
      before(:each) { @parent = create_parent(factory) }

      let(:forms) { ["#{path}/#{@parent.id}/edit", *("#{path}/new" if on_new)] }

      it "só acrescenta linha nova, sem linha órfã no banco (controle)" do
        forms.each { |form| expect_only_new_rows(form, association) }
      end

      it "só acrescenta linha nova, com linha órfã no banco", pending: "issue #854" do
        orphan(row, @parent.class, association)
        forms.each { |form| expect_only_new_rows(form, association) }
      end
    end
  end

  # O registro único do outro lado (belongs_to) usa o mesmo rodapé para trocar o
  # existente, sem depender de linha órfã, e essa troca continua.
  it "a configuração existente segue oferecida no processo de ranking (controle)" do
    FactoryBot.create(:ranking_config, name: "Ranking existente")
    get "/ranking_processes/new"

    expect(response).to have_http_status(:ok)
    expect(offers_existing?(:ranking_config)).to be(true)
  end

  # O seletor das participações em banca é declarado sem opções, e só o
  # "Adicionar Existente" o abre.
  it "a busca no seletor de participações em banca não responde erro interno", pending: "issue #854" do
    get "/thesis_defense_committee_participations/browse", params: { search: "a" }, xhr: true,
      env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
    expect(response.status).to be < 500
  rescue ActiveRecord::RecordNotFound
    # Sem o seletor, o endereço cai no de um registro que não existe: 404.
  end
end
