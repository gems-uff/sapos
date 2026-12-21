# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #604: a candidatura que nasce no apply#create (processo sem
# pre-inscricao) passa pelo reCAPTCHA, nos dois botoes. Salvar e enviar sobre a
# candidatura que ja existe nao o pedem de novo.
RSpec.describe "Inscricao: reCAPTCHA na criacao", type: :request do
  include AdmissionsScenarioHelpers

  before(:each) do
    @template = create_admission_template("Inscricao", {
      "Dado" => { field_type: Admissions::FormField::STRING, configuration: { required: true } },
    })
    @campo = @template.fields.find_by!(name: "Dado")
    @process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "recaptcha", form_template: @template,
      require_session: false, start_date: Date.current - 10.days,
      end_date: Date.current + 10.days, edit_date: Date.current + 20.days
    )
    allow(Rails.application.config).to receive(:should_use_recaptcha).and_return(true)
    allow_any_instance_of(ActionView::Base).to receive(:recaptcha_tags)
      .and_return('<div class="g-recaptcha"></div>'.html_safe)
    ActionMailer::Base.deliveries.clear
  end

  after(:each) { ActionMailer::Base.deliveries.clear }

  def captcha(resultado)
    allow_any_instance_of(Admissions::ApplyController).to receive(:verify_recaptcha).and_return(resultado)
  end

  def criar(dado, rascunho:)
    params = { record: {
      name: "ZZ Pessoa", email: "zzcaptcha@example.com",
      filled_form_attributes: {
        enable_submission: "1",
        fields_attributes: { "0" => { form_field_id: @campo.id, value: dado } },
      },
    } }
    params[:save_draft] = "1" if rascunho
    post admission_apply_index_path(admission_id: @process.simple_id), params: params
  end

  [["Salvar", true, ""], ["Enviar inscricao", false, "preenchido"]].each do |botao, rascunho, dado|
    describe botao do
      it "recusado: nao cria candidatura nem manda e-mail, e a tela volta preenchida" do
        captcha(false)

        expect { criar(dado, rascunho:) }.not_to change(Admissions::AdmissionApplication, :count)

        expect(response).to have_http_status(:ok)
        expect(ActionMailer::Base.deliveries).to be_empty
        html = Nokogiri::HTML(response.body)
        expect(html.at_css("#record_name")["value"]).to eq("ZZ Pessoa")
        expect(html.at_css("#record_email")["value"]).to eq("zzcaptcha@example.com")
        expect(html.at_css("#submit")).to be_present
      end

      it "controle: aprovado cria a candidatura" do
        captcha(true)

        expect { criar(dado, rascunho:) }.to change(Admissions::AdmissionApplication, :count).by(1)
      end
    end
  end

  it "controle: atualizar candidatura que ja existe nao pede reCAPTCHA" do
    captcha(true)
    criar("", rascunho: true)
    application = Admissions::AdmissionApplication.find_by!(email: "zzcaptcha@example.com")
    expect_any_instance_of(Admissions::ApplyController).not_to receive(:verify_recaptcha)

    put admission_apply_path(admission_id: @process.simple_id, id: application.token), params: {
      save_draft: "1",
      record: { filled_form_attributes: {
        id: application.filled_form.id, enable_submission: "1",
        fields_attributes: { "0" => { form_field_id: @campo.id, value: "" } },
      } },
    }

    expect(response).to have_http_status(:redirect)
  end

  it "mostra o widget na tela de nova inscricao" do
    get new_admission_apply_path(admission_id: @process.simple_id)

    expect(response.body).to include("g-recaptcha")
  end

  it "controle: sem reCAPTCHA configurado, a tela nao mostra o widget" do
    allow(Rails.application.config).to receive(:should_use_recaptcha).and_return(false)

    get new_admission_apply_path(admission_id: @process.simple_id)

    expect(response.body).not_to include("g-recaptcha")
  end
end
