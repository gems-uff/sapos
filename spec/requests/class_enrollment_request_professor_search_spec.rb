# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Pedidos de inscricao em disciplina: busca por professor", type: :request do
  before(:each) do
    @professor = FactoryBot.create(
      :professor, name: "Professor buscado", email: "professor.buscado@example.com"
    )
    @colleague = FactoryBot.create(
      :professor, name: "Professor colega", email: "professor.colega@example.com"
    )
    @other_professor = FactoryBot.create(
      :professor, name: "Professor de controle", email: "professor.controle@example.com"
    )
    @course_class = FactoryBot.create(
      :course_class, year: 2020, semester: 1,
      professors: [@professor, @colleague]
    )
    @other_course_class = FactoryBot.create(
      :course_class, year: 2020, semester: 1, professors: [@other_professor]
    )

    @enrollment = FactoryBot.create(
      :enrollment, admission_date: Date.new(2019, 3, 1)
    )
    @pedido = FactoryBot.create(
      :enrollment_request, enrollment: @enrollment, year: 2020, semester: 1
    )
    @cer = FactoryBot.create(
      :class_enrollment_request, enrollment_request: @pedido,
      course_class: @course_class, status: ClassEnrollmentRequest::VALID
    )
    other_enrollment = FactoryBot.create(
      :enrollment, admission_date: Date.new(2019, 3, 1)
    )
    other_pedido = FactoryBot.create(
      :enrollment_request, enrollment: other_enrollment, year: 2020, semester: 1
    )
    @other_cer = FactoryBot.create(
      :class_enrollment_request, enrollment_request: other_pedido,
      course_class: @other_course_class, status: ClassEnrollmentRequest::VALID
    )

    sign_in create_confirmed_user(
      [FactoryBot.create(:role_administrador)], "admin@example.com"
    )
    @notifications = []
    allow(Notifier).to receive(:send_emails) do |notifications:|
      @notifications.concat(notifications)
      nil
    end
  end

  def buscar_pelo_professor
    get class_enrollment_requests_path,
      params: { search: { professor: @professor.id } }
  end

  def ids_listados
    Nokogiri::HTML(response.body).css("tr.record[data-refresh]")
      .map { |row| row["data-refresh"].to_i }
  end

  it "filtra os pedidos sem ocultar os colegas da turma" do
    buscar_pelo_professor

    expect(response).to have_http_status(:ok)
    expect(ids_listados).to contain_exactly(@cer.id)

    row = Nokogiri::HTML(response.body)
      .at_css("tr.record[data-refresh='#{@cer.id}']")
    expect(row.text).to include(@professor.name, @colleague.name)
  end

  it "notifica todos os professores ao efetivar pela lista filtrada" do
    now = Time.current
    FactoryBot.create(
      :class_schedule, year: 2020, semester: 1,
      period_start: now - 1.hour,
      enrollment_insert: now + 1.hour,
      enrollment_remove: now + 1.hour
    )

    buscar_pelo_professor
    expect(response).to have_http_status(:ok)

    post effect_class_enrollment_requests_path

    expect(response).to redirect_to(class_enrollment_requests_path)
    expect(@cer.reload.status).to eq(ClassEnrollmentRequest::EFFECTED)
    expect(@other_cer.reload.status).to eq(ClassEnrollmentRequest::VALID)

    recipients = @notifications.flat_map do |notification|
      notification[:to].to_s.split(/,\s*/)
    end
    expect(recipients).to include(@professor.email, @colleague.email)
  end
end
