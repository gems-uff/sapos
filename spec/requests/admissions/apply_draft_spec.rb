# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Issue #604, item 2: "Salvar" grava a candidatura com obrigatorio em branco
# (is_filled: false, "Pendente"); so "Enviar inscricao" confere os obrigatorios.
# Os exemplos sem marca "controle" falham antes do conserto; os de controle
# passam antes e depois e provam que a falha dos outros vem do rascunho.
RSpec.describe "Rascunho da inscricao", type: :request do
  include AdmissionsScenarioHelpers

  before(:each) do
    @template = create_admission_template("Inscricao", {
      "Dado" => { field_type: Admissions::FormField::STRING, configuration: { required: true } },
    })
    @campo = @template.fields.find_by!(name: "Dado")
    @process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "rascunho", form_template: @template,
      require_session: false, start_date: Date.current - 10.days,
      end_date: Date.current + 10.days, edit_date: Date.current + 20.days
    )
    ActionMailer::Base.deliveries.clear
  end

  after(:each) do
    ActionMailer::Base.deliveries.clear
  end

  def criar(dado, email: "zzrascunho@example.com", rascunho: false)
    params = { record: {
      name: "ZZ Pessoa", email: email,
      filled_form_attributes: {
        enable_submission: "1",
        fields_attributes: { "0" => { form_field_id: @campo.id, value: dado } },
      },
    } }
    params[:save_draft] = "1" if rascunho
    post admission_apply_index_path(admission_id: @process.simple_id), params: params
  end

  # Candidatura que ja existe como rascunho, como a pre-inscricao a deixa.
  def rascunho_existente
    Admissions::AdmissionApplication.create!(
      admission_process: @process, name: "ZZ Pessoa", email: "zzexistente@example.com",
      filled_form: Admissions::FilledForm.new(is_filled: false, form_template: @template)
    )
  end

  def atualizar(application, dado, rascunho: false)
    params = { record: {
      filled_form_attributes: {
        id: application.filled_form.id, enable_submission: "1",
        fields_attributes: { "0" => { form_field_id: @campo.id, value: dado } },
      },
    } }
    params[:save_draft] = "1" if rascunho
    put admission_apply_path(admission_id: @process.simple_id, id: application.token), params: params
  end

  def enviados
    ActionMailer::Base.deliveries
  end

  describe "criar" do
    it "controle: sem save_draft, obrigatorio em branco e recusado" do
      expect { criar("") }.not_to change(Admissions::AdmissionApplication, :count)
      expect(response).to have_http_status(:ok)
    end

    it "grava como rascunho com o obrigatorio em branco" do
      expect { criar("", rascunho: true) }
        .to change(Admissions::AdmissionApplication, :count).by(1)

      expect(response).to have_http_status(:redirect)
      expect(flash[:notice]).to include(I18n.l(@process.end_date))
      application = Admissions::AdmissionApplication.find_by!(email: "zzrascunho@example.com")
      expect(application.filled_form.is_filled).to be(false)
      expect(application.submission_time).to be_nil
    end

    it "manda um e-mail com o codigo, que nao diz que a inscricao foi realizada" do
      criar("", rascunho: true)

      application = Admissions::AdmissionApplication.find_by!(email: "zzrascunho@example.com")
      expect(enviados.size).to eq(1)
      corpo = (enviados.first.text_part || enviados.first).body.decoded.to_s
      # o codigo tambem por extenso, nao so dentro do link
      expect(corpo.scan(application.token).size).to be >= 2
      expect(corpo).to include("NÃO foi enviada")
      expect(corpo).to include(I18n.l(@process.end_date))
      expect(corpo).not_to include("foi realizada com sucesso")
    end

    it "controle: rascunho com e-mail invalido e recusado" do
      expect { criar("", email: "sem-arroba", rascunho: true) }
        .not_to change(Admissions::AdmissionApplication, :count)
      expect(response).to have_http_status(:ok)
    end
  end

  describe "atualizar" do
    it "salva de novo o rascunho em branco, sem e-mail e sem submeter" do
      application = rascunho_existente

      atualizar(application, "", rascunho: true)

      expect(response).to have_http_status(:redirect)
      expect(flash[:notice]).to include(I18n.l(@process.end_date))
      expect(application.reload.filled_form.is_filled).to be(false)
      expect(application.submission_time).to be_nil
      expect(enviados).to be_empty
    end

    it "controle: enviar sem o obrigatorio e recusado e continua rascunho" do
      application = rascunho_existente

      atualizar(application, "")

      expect(response).to have_http_status(:ok)
      expect(application.reload.filled_form.is_filled).to be(false)
      expect(application.submission_time).to be_nil
    end

    it "controle: enviar com tudo preenchido submete e manda um e-mail" do
      application = rascunho_existente

      atualizar(application, "preenchido")

      expect(response).to have_http_status(:redirect)
      expect(application.reload.filled_form.is_filled).to be(true)
      expect(application.submission_time).to be_present
      expect(enviados.size).to eq(1)
    end

    it "controle: save_draft numa inscricao ja enviada e ignorado" do
      application = rascunho_existente
      atualizar(application, "preenchido")
      expect(application.reload.filled_form.is_filled).to be(true)

      atualizar(application, "", rascunho: true)

      expect(response).to have_http_status(:ok)
      expect(application.reload.filled_form.is_filled).to be(true)
      expect(application.filled_form.fields.find_by!(form_field_id: @campo.id).value).to eq("preenchido")
    end

    it "controle: depois do fim do prazo o rascunho nao e salvo, mesmo com edit_date" do
      application = rascunho_existente
      @process.update_columns(start_date: Date.current - 20.days, end_date: Date.current - 1.day)

      atualizar(application, "", rascunho: true)

      expect(response).to redirect_to(
        admission_apply_path(admission_id: @process.simple_id, id: application.token)
      )
      expect(flash[:alert]).to eq(I18n.t("errors.admissions.closed_process"))
    end
  end

  describe "tela" do
    def botao
      Nokogiri::HTML(response.body).at_css("input[type=submit][name=save_draft]")
    end

    it "oferece Salvar sem validacao do navegador na inscricao nova" do
      get new_admission_apply_path(admission_id: @process.simple_id)

      expect(botao).to be_present
      expect(botao["formnovalidate"]).to be_present
    end

    it "controle: nao oferece Salvar na inscricao ja enviada" do
      application = rascunho_existente
      atualizar(application, "preenchido")

      get edit_admission_apply_path(admission_id: @process.simple_id, id: application.token)

      expect(response).to have_http_status(:ok)
      expect(botao).to be_nil
    end
  end
end
