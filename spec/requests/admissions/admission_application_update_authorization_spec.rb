# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A tela de edição da candidatura só abre o formulário a quem é da comissão da
# fase atual, enquanto a fase não foi decidida, ou a quem tem a edição total. O
# Ability é mais largo: basta uma pendência na candidatura, de qualquer fase e
# já resolvida, para o professor poder alterá-la. A gravação tem de seguir a
# regra da tela, e não só o Ability. Cada exemplo manda tudo o que a tela da
# fase atual leva -- nome, campo e arquivo do formulário principal, a carta já
# entregue marcada para sair, a ficha compartilhada da fase e o parecer -- e
# confere o que ficou gravado. Os de recusa mandam também o parecer das outras
# fases. A recusa volta na própria tela, com o motivo, como a de um formulário
# inválido (200).
RSpec.describe "Quem grava pela edição da candidatura", type: :request do
  before(:each) do
    allow(Notifier).to receive(:send_emails)

    inscricao = create_admission_template("Inscricao", {
      "Dado" => Admissions::FormField::STRING, "Anexo" => Admissions::FormField::FILE,
    })
    @carta = create_admission_template(
      "Carta", { "Texto" => Admissions::FormField::STRING },
      template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
    )
    @ficha = create_admission_template("Ficha", { "Resumo" => Admissions::FormField::STRING })
    @parecer = create_admission_template("Parecer", { "Nota" => Admissions::FormField::NUMBER })
    @processo = FactoryBot.create(
      :admission_process, name: "Com fases", simple_url: "quem-grava",
      form_template: inscricao, letter_template: @carta, min_letters: 0, max_letters: 3,
      staff_can_edit: true,
      start_date: Date.current - 10.days, end_date: Date.current + 10.days, edit_date: Date.current + 20.days
    )
    @anterior, @atual, @seguinte = [1, 2, 3].map do |ordem|
      add_phase(@processo, ordem, shared_form: @ficha, member_form: @parecer,
        can_edit_candidate: true, candidate_can_edit: true)
    end
    @membro = professor_user("grava-membro@ic.uff.br")
    @comissao = add_committee(@atual, [@membro])
    @inscricao = create_application(
      @processo, name: "Candidata", fields: { "Dado" => "de antes" }, admission_phase: @atual
    )
    @atual.create_pendencies_for_candidate(@inscricao)
    formulario = FactoryBot.create(:filled_form, form_template: @carta, is_filled: true)
    fill_fields(formulario, { "Texto" => "recomendo" })
    @pedido = FactoryBot.create(
      :letter_request, admission_application: @inscricao, name: "Recomendador",
      email: "recomendador@example.com", filled_form: formulario
    )
  end

  def pendencia(usuario, fase, status: Admissions::AdmissionPendency::OK)
    Admissions::AdmissionPendency.create!(
      admission_application: @inscricao, admission_phase: fase, user: usuario,
      mode: Admissions::AdmissionPendency::MEMBER, status: status
    )
  end

  def formulario_com(template, valor)
    { enable_submission: "1", fields_attributes: { "0" => { form_field_id: template.fields.first.id, value: valor } } }
  end

  def envio(usuario, fases: [@atual])
    dado = @inscricao.filled_form.fields.first
    {
      name: "Nome Trocado",
      filled_form_attributes: {
        id: @inscricao.filled_form.id, enable_submission: "1",
        fields_attributes: {
          "0" => { id: dado.id, form_field_id: dado.form_field_id, value: "forjado" },
          "1" => {
            form_field_id: @inscricao.filled_form.form_template.fields.find_by!(name: "Anexo").id,
            file: Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/user.png"), "image/png"),
          },
        },
      },
      letter_requests_attributes: { "0" => { id: @pedido.id, name: @pedido.name, email: @pedido.email, _destroy: "1" } },
      results_attributes: { "0" => {
        mode: Admissions::AdmissionPhaseResult::SHARED, admission_phase_id: @atual.id,
        filled_form_attributes: formulario_com(@ficha, "resumo forjado"),
      } },
      evaluations_attributes: fases.each_with_index.to_h do |fase, i|
        [i.to_s, {
          user_id: usuario.id, admission_phase_id: fase.id, filled_form_attributes: formulario_com(@parecer, "9"),
        }]
      end,
    }
  end

  # O navegador grava por três caminhos: a edição aberta na lista vai por um
  # iframe, em multipart; em página inteira, por HTML; e por xhr.
  def gravar(usuario, edicao_total: false, record: envio(usuario), caminho: :xhr)
    sign_in usuario
    parametros = { can_edit_override: (edicao_total ? "1" : ""), record: record }
    parametros[:iframe] = "true" if caminho == :iframe
    put admission_application_path(@inscricao), xhr: caminho == :xhr, params: parametros
    expect(request.media_type).to eq("multipart/form-data") if caminho == :iframe
  end

  # O que mudou na candidatura.
  def gravado(dado = "de antes")
    inscricao = Admissions::AdmissionApplication.find(@inscricao.id)
    itens = []
    itens << :nome if inscricao.name != "Candidata"
    itens << :formulario if inscricao.filled_form.fields.first.value != dado
    itens << :anexo if inscricao.filled_form.fields.any? { |campo| campo.file.present? }
    itens << :carta_removida unless Admissions::LetterRequest.exists?(@pedido.id)
    itens << :ficha if inscricao.results.any? { |resultado| resultado.filled_form.is_filled }
    itens << :parecer if inscricao.evaluations.any? { |avaliacao| avaliacao.filled_form.is_filled }
    itens
  end

  def espera_recusa(usuario, **opcoes)
    espera_nada_gravado(usuario, record: envio(usuario, fases: [@anterior, @atual, @seguinte]), **opcoes)
    expect(response.body).to include(recusa)
    espera_formulario_fechado
  end

  # A edição está aberta para quem envia, mas o envio traz formulário que não
  # está.
  def espera_envio_recusado(usuario, record)
    espera_nada_gravado(usuario, record: record)
    expect(response.body).to include(
      I18n.t("activerecord.errors.models.admissions/admission_application.update_closed_form")
    )
  end

  def espera_nada_gravado(usuario, **opcoes)
    dado = @inscricao.filled_form.fields.first.value
    banco = estado_do_banco

    gravar(usuario, **opcoes)

    expect(gravado(dado)).to eq([])
    expect(estado_do_banco).to eq(banco)
    expect(response).to have_http_status(:ok)
  end

  def recusa
    I18n.t("activerecord.errors.models.admissions/admission_application.update_not_allowed")
  end

  # Nem versão, nem arquivo guardado, nem pendência resolvida.
  def estado_do_banco
    [
      PaperTrail::Version.where("item_type LIKE 'Admissions::%'").count,
      CarrierWave::Storage::ActiveRecord::ActiveRecordFile.count,
      @inscricao.pendencies.order(:id).pluck(:id, :status, :updated_at),
      Admissions::FilledForm.order(:id).pluck(:id, :is_filled, :updated_at),
      Admissions::FilledFormField.order(:id).pluck(:id, :value, :updated_at),
    ]
  end

  # O formulário volta como a tela de edição o mostra a quem não pode abri-lo:
  # sem campo, sem as respostas nem os pedidos de carta. O que o envio trazia
  # só aparece na área do que foi digitado e não foi gravado.
  def espera_formulario_fechado
    expect(response.body).to include("Acesso inválido")
    ["de antes", "Recomendador", "recomendador@example.com", "record[", "record\\["]
      .each { |texto| expect(response.body).not_to include(texto) }
    return if request.params[:iframe]

    pagina = pagina_devolvida
    pagina.at_css(".refused-submission").remove
    expect(pagina.text).to include("Acesso inválido")
    ["forjado", "Nome Trocado"].each { |texto| expect(pagina.to_html).not_to include(texto) }
  end

  def espera_tela_fechada(usuario)
    sign_in usuario
    get edit_admission_application_path(@inscricao), xhr: true
    expect(response.body).to include("Acesso inválido")
  end

  def gestor(papel)
    create_confirmed_user([FactoryBot.create(papel)], "grava-#{papel.to_s.dasherize}@ic.uff.br", "Gestor")
  end

  describe "o professor a quem a tela nao abre o formulario nao grava nada" do
    { "ja resolvida" => Admissions::AdmissionPendency::OK,
      "em aberto" => Admissions::AdmissionPendency::PENDENT }.each do |situacao, status|
      it "com pendencia #{situacao} so da fase anterior" do
        outro = professor_user("grava-outro@ic.uff.br")
        add_committee(@anterior, [outro])
        pendencia(outro, @anterior, status: status)

        espera_tela_fechada(outro)
        espera_recusa(outro)
      end
    end

    it "com pendencia so da fase seguinte" do
      outro = professor_user("grava-outro@ic.uff.br")
      add_committee(@seguinte, [outro])
      pendencia(outro, @seguinte)

      espera_tela_fechada(outro)
      espera_recusa(outro)
    end

    it "que saiu da comissao da fase atual, com pendencia de quando era da anterior" do
      pendencia(@membro, @anterior)
      Admissions::AdmissionCommitteeMember.find_by!(admission_committee: @comissao, user: @membro).destroy!

      espera_tela_fechada(@membro)
      espera_recusa(@membro)
    end

    # A pendência se refaz quando muda a comissão, e não quando muda a resposta
    # de que a condição dela depende.
    it "de comissao da fase atual cuja condicao a candidatura deixou de satisfazer" do
      @comissao.update!(form_condition: field_condition("Dado", "=", "de antes"))
      @inscricao.filled_form.fields.first.update!(value: "corrigido")

      espera_tela_fechada(@membro)
      espera_recusa(@membro)
    end

    Admissions::AdmissionApplication::END_OF_PHASE_STATUSES.each do |status|
      it "da comissao, na candidatura em #{status}" do
        @inscricao.update!(status: status)

        espera_tela_fechada(@membro)
        espera_recusa(@membro)
      end
    end

    it "da comissao, na candidatura que voltou para antes das fases" do
      @inscricao.update!(admission_phase: nil)

      espera_tela_fechada(@membro)
      espera_recusa(@membro)
    end

    # Os caminhos com que a tela grava de verdade.
    %i[iframe html].each do |caminho|
      it "da comissao, na candidatura decidida, gravando por #{caminho}" do
        @inscricao.update!(status: Admissions::AdmissionApplication::APPROVED)

        espera_recusa(@membro, caminho: caminho)
        expect(response.media_type).to eq("text/html")
        expect(response.body.include?("parent")).to be(caminho == :iframe)
      end

      it "com pendencia so da fase anterior, gravando por #{caminho}" do
        outro = professor_user("grava-outro@ic.uff.br")
        pendencia(outro, @anterior)

        espera_recusa(outro, caminho: caminho)
      end
    end

    it "e o envio nem e atribuido a candidatura" do
      @inscricao.update!(status: Admissions::AdmissionApplication::APPROVED)
      expect_any_instance_of(Admissions::AdmissionApplication).not_to receive(:assign_form)

      espera_recusa(@membro)
    end

    it "mandando o parametro da edicao total" do
      outro = professor_user("grava-outro@ic.uff.br")
      pendencia(outro, @anterior)

      espera_recusa(outro, edicao_total: true)
    end
  end

  it "o professor da comissao de outro edital nao alcanca a candidatura" do
    outro_edital = FactoryBot.create(:admission_process, name: "Outro", simple_url: "outro-edital",
      form_template: @processo.form_template)
    outro = professor_user("grava-outro@ic.uff.br")
    add_committee(add_phase(outro_edital, 1, member_form: @parecer), [outro])

    gravar(outro)

    expect(response).to have_http_status(:not_found)
    expect(gravado).to eq([])
  end

  %i[role_administrador role_coordenacao role_secretaria].each do |papel|
    describe "com #{papel}" do
      it "nao grava pela edicao comum, sem ser da comissao" do
        usuario = gestor(papel)

        espera_tela_fechada(usuario)
        espera_recusa(usuario)
      end

      it "nao grava pela edicao total que o processo nao permite" do
        @processo.update!(staff_can_edit: false)

        espera_recusa(gestor(papel), edicao_total: true)
      end

      # Controle: a edição comum de quem é também da comissão.
      it "grava pela edicao comum, sendo da comissao" do
        usuario = gestor(papel)
        FactoryBot.create(:admission_committee_member, user: usuario,
          admission_committee: Admissions::AdmissionCommittee.find(@comissao.id))

        gravar(usuario)

        expect(response).to have_http_status(:ok)
        expect(gravado).to eq(%i[nome formulario anexo carta_removida ficha parecer])
      end

      # Controle: a edição total vale em qualquer fase e situação.
      it "grava pela edicao total, na fase, decidida e antes das fases" do
        usuario = gestor(papel)
        [{}, { status: Admissions::AdmissionApplication::REPROVED }, { status: nil, admission_phase: nil }]
          .each_with_index do |situacao, i|
            @inscricao.update!(situacao)

            gravar(usuario, edicao_total: true, record: { name: "Nome #{i}" })

            expect(response).to have_http_status(:ok)
            expect(@inscricao.reload.name).to eq("Nome #{i}")
          end
      end
    end
  end

  # Controles: o que a tela oferece continua gravando.
  describe "o membro da comissao da fase atual" do
    it "grava o formulario, a ficha e o proprio parecer" do
      gravar(@membro)

      expect(response).to have_http_status(:ok)
      expect(gravado).to eq(%i[nome formulario anexo carta_removida ficha parecer])
      expect(@inscricao.evaluations.map { |avaliacao| [avaliacao.admission_phase, avaliacao.user] })
        .to eq([[@atual, @membro]])
    end

    it "nao grava nada quando o envio traz tambem o parecer de outra fase" do
      pendencia(@membro, @anterior)

      [@anterior, @seguinte].each do |fase|
        espera_envio_recusado(@membro, envio(@membro, fases: [@atual, fase]))
      end
    end

    it "com pendencia tambem da fase anterior, grava na atual" do
      pendencia(@membro, @anterior)

      gravar(@membro, caminho: :iframe)

      expect(gravado).to eq(%i[nome formulario anexo carta_removida ficha parecer])
    end

    it "grava so a ficha e o parecer quando a fase nao deixa editar o candidato" do
      @atual.update!(can_edit_candidate: false)

      gravar(@membro, record: envio(@membro).slice(:results_attributes, :evaluations_attributes))

      expect(response).to have_http_status(:ok)
      expect(gravado).to eq(%i[ficha parecer])
    end

    it "nao grava nada quando o envio traz o formulario ou as cartas que a fase nao deixa editar" do
      @atual.update!(can_edit_candidate: false)

      espera_envio_recusado(@membro, envio(@membro))
      %i[name filled_form_attributes letter_requests_attributes].each do |parte|
        espera_envio_recusado(@membro, envio(@membro).slice(parte, :evaluations_attributes))
      end
    end

    it "grava na candidatura cuja consolidacao deu erro" do
      @inscricao.update!(status: Admissions::AdmissionApplication::ERROR)

      gravar(@membro)

      expect(response).to have_http_status(:ok)
      expect(gravado).to include(:parecer)
    end

    it "grava depois de encerrado o edital" do
      @processo.update!(start_date: Date.current - 40.days, end_date: Date.current - 20.days,
        edit_date: Date.current - 15.days)

      gravar(@membro)

      expect(response).to have_http_status(:ok)
      expect(gravado).to include(:parecer)
    end

    it "grava quando a candidatura satisfaz a condicao da comissao, mesmo que o envio a mude" do
      @comissao.update!(form_condition: field_condition("Dado", "=", "de antes"))

      gravar(@membro)

      expect(response).to have_http_status(:ok)
      expect(gravado).to include(:formulario, :parecer)
    end
  end

  # Controle: a página pública não passa pela edição interna.
  it "o candidato continua gravando a propria inscricao pela pagina publica" do
    @inscricao.update!(status: nil)
    record = envio(@membro).slice(:filled_form_attributes)

    enter_application(@inscricao)
    put admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token), params: { record: record }

    expect(response).to have_http_status(:redirect)
    expect(gravado).to eq(%i[formulario anexo])
  end
end
