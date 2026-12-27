# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# O e-mail do pedido de carta é o endereço para onde o link da carta viaja, e
# quem abre o link a preenche no lugar do recomendador. Pela tela interna, só
# quem tem a edição total da candidatura troca o do pedido ainda não
# respondido; a comissão que a fase deixa editar o candidato altera o resto do
# pedido. Cada envio de quem não troca leva junto um telefone novo, que tem de
# ser gravado: sem isso, o e-mail que ficou não prova nada.
RSpec.describe "Troca do e-mail do pedido de carta pela tela interna", type: :request do
  let(:antes) { "recomendador@example.com" }
  let(:depois) { "outra-caixa@example.com" }

  before(:each) do
    @enviadas = []
    allow(Notifier).to receive(:send_emails) do |notifications:|
      @enviadas.concat(notifications)
      nil # entregue: send_emails devolve só o que não saiu
    end

    inscricao = create_admission_template("Inscricao", { "Dado" => Admissions::FormField::STRING })
    @carta = create_admission_template(
      "Carta", {
        "Parecer" => Admissions::FormField::STRING,
        "Correio" => { field_type: Admissions::FormField::STRING, sync: Admissions::FormField::SYNC_EMAIL },
      }, template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
    )
    @processo = FactoryBot.create(
      :admission_process, name: "Com carta", simple_url: "carta-email-interno",
      form_template: inscricao, letter_template: @carta, min_letters: 0, max_letters: 3, staff_can_edit: true,
      require_session: false,
      start_date: Date.current - 10.days, end_date: Date.current + 10.days, edit_date: Date.current + 20.days
    )
    parecer = create_admission_template("Parecer do membro", { "Nota" => Admissions::FormField::NUMBER })
    @fase = add_phase(@processo, 1, member_form: parecer, can_edit_candidate: true, candidate_can_edit: true)
    @membro = professor_user("carta-email-membro@ic.uff.br")
    @comissao = add_committee(@fase, [@membro])
    @inscricao = create_application(@processo, name: "Candidata", fields: { "Dado" => "dado" }, admission_phase: @fase)
    @fase.create_pendencies_for_candidate(@inscricao)
    @pedido = pedido_de_carta(respondida: false)
    @codigo = @pedido.access_token
  end

  def pedido_de_carta(respondida:)
    formulario = FactoryBot.create(:filled_form, form_template: @carta, is_filled: respondida)
    fill_fields(formulario, { "Parecer" => (respondida ? "resposta" : nil), "Correio" => antes })
    FactoryBot.create(
      :letter_request, admission_application: @inscricao, name: "Recomendador", email: antes,
      telephone: "2100", filled_form: formulario
    )
  end

  def usuario(papel)
    vinculo = papel == :role_aluno ? { student: FactoryBot.create(:student) } : {}
    create_confirmed_user(
      [FactoryBot.create(papel)], "carta-email-#{papel.to_s.dasherize}@ic.uff.br", "Usuario", **vinculo
    )
  end

  def gravar(pedido = @pedido, email: depois, edicao_total: false, **atributos)
    put admission_application_path(@inscricao), xhr: true, params: {
      can_edit_override: (edicao_total ? "1" : ""),
      record: { letter_requests_attributes: {
        "0" => { id: pedido.id, name: pedido.name, email: email, telephone: "2199", **atributos },
      } },
    }
  end

  def espera_troca
    expect(@pedido.reload.email).to eq(depois)
    expect(@pedido.telephone).to eq("2199")
    expect(@pedido.access_token).not_to eq(@codigo)
    expect(@enviadas.map { |mensagem| mensagem[:to] }).to eq([depois])
    expect(@enviadas.first[:body]).to include(@pedido.access_token)
  end

  def espera_so_o_resto
    expect(@pedido.reload.telephone).to eq("2199")
    espera_endereco_de_antes
  end

  def espera_nada
    expect(@pedido.reload.telephone).to eq("2100")
    espera_endereco_de_antes
  end

  def espera_endereco_de_antes
    expect(@enviadas).to be_empty
    expect(@pedido.email).to eq(antes)
    expect(@pedido.access_token).to eq(@codigo)
  end

  describe "pedido ainda nao respondido" do
    %i[role_administrador role_coordenacao role_secretaria].each do |papel|
      context "com #{papel}" do
        before(:each) do
          @usuario = usuario(papel)
          sign_in @usuario
        end

        it "troca o e-mail na edicao total, e o link novo segue para o endereco novo" do
          gravar(edicao_total: true)

          espera_troca
        end

        it "nao troca na edicao comum, de quem tambem e membro da comissao" do
          FactoryBot.create(:admission_committee_member, admission_committee: @comissao, user: @usuario)

          gravar

          espera_so_o_resto
        end

        it "nao troca quando o processo nao permite a edicao total" do
          @processo.update!(staff_can_edit: false)
          FactoryBot.create(:admission_committee_member, admission_committee: @comissao, user: @usuario)

          gravar(edicao_total: true)

          espera_so_o_resto
        end
      end
    end

    context "com o professor membro da comissao, na fase dela" do
      before(:each) { sign_in @membro }

      it "nao troca o e-mail, nem recebe o link, e grava o resto do pedido" do
        gravar(name: "Recomendador Corrigido")

        espera_so_o_resto
        expect(@pedido.name).to eq("Recomendador Corrigido")
      end

      it "nao troca o e-mail mandando o parametro da edicao total" do
        gravar(edicao_total: true)

        espera_so_o_resto
      end

      it "nao troca o e-mail pelo campo da carta sincronizado com ele" do
        correio = @pedido.filled_form.fields.joins(:form_field).find_by!(form_fields: { name: "Correio" })

        gravar(email: antes, filled_form_attributes: {
          id: @pedido.filled_form.id, enable_submission: "1",
          fields_attributes: { "0" => { id: correio.id, form_field_id: correio.form_field_id, value: depois } },
        })

        espera_so_o_resto
        expect(correio.reload.value).to eq(antes)
      end

      it "nao altera nem a caixa das letras do e-mail" do
        gravar(email: antes.upcase)

        espera_so_o_resto
      end

      # Controle: o pedido que nasce na edição fica com o endereço digitado, e
      # nenhuma mensagem sai na hora.
      it "acrescenta pedido com o e-mail que digita" do
        put admission_application_path(@inscricao), xhr: true, params: {
          can_edit_override: "",
          record: { letter_requests_attributes: { "0" => { name: "Outro Recomendador", email: depois } } },
        }

        expect(@inscricao.reload.letter_requests.pluck(:email)).to contain_exactly(antes, depois)
        expect(@enviadas).to be_empty
      end

      it "nao altera o pedido na fase que nao deixa a comissao editar o candidato" do
        @fase.update!(can_edit_candidate: false)

        gravar

        espera_nada
      end
    end

    # Fora da comissão da fase atual, mas com a candidatura ao alcance por uma
    # pendência antiga.
    it "nao troca com o professor que tem so pendencia de outra fase" do
      anterior = add_phase(@processo, 2)
      outro = professor_user("carta-email-anterior@ic.uff.br")
      Admissions::AdmissionPendency.create!(
        admission_application: @inscricao, admission_phase: anterior, user: outro,
        mode: Admissions::AdmissionPendency::MEMBER, status: Admissions::AdmissionPendency::OK
      )
      sign_in outro

      gravar

      @pedido.reload
      espera_endereco_de_antes
    end

    it "nao altera nada com o professor fora da comissao" do
      sign_in professor_user("carta-email-fora@ic.uff.br")

      gravar(edicao_total: true)

      espera_nada
    end

    %i[role_aluno role_desconhecido].each do |papel|
      it "nao altera nada com #{papel}" do
        sign_in usuario(papel)

        gravar(edicao_total: true)

        espera_nada
      end
    end

    it "nao altera nada sem login" do
      gravar(edicao_total: true)

      espera_nada
    end

    # Controle: o candidato troca o recomendador da própria inscrição pela
    # página pública, que não é a tela interna.
    it "o candidato continua trocando pela pagina da inscricao" do
      dado = @inscricao.filled_form.fields.first
      put admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token), params: { record: {
        filled_form_attributes: {
          id: @inscricao.filled_form.id, enable_submission: "1",
          fields_attributes: { "0" => { id: dado.id, form_field_id: dado.form_field_id, value: "dado" } },
        },
        letter_requests_attributes: { "0" => { id: @pedido.id, name: @pedido.name, email: depois } },
      } }

      expect(@pedido.reload.email).to eq(depois)
      expect(@pedido.access_token).not_to eq(@codigo)
      expect(@enviadas.map { |mensagem| mensagem[:to] }).to include(depois)
    end
  end

  # O pedido já respondido não muda de endereço com ninguém
  # (LetterRequest#follow_email_change).
  describe "pedido ja respondido" do
    before(:each) do
      @pedido = pedido_de_carta(respondida: true)
      @codigo = @pedido.access_token
    end

    it "nao troca nem na edicao total" do
      sign_in usuario(:role_administrador)

      gravar(edicao_total: true)

      espera_so_o_resto
    end

    it "nao troca com o membro da comissao" do
      sign_in @membro

      gravar

      espera_so_o_resto
    end
  end

  describe "a tela" do
    def linha_do_pedido(**params)
      get edit_admission_application_path(@inscricao), params: params, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
      expect(response).to have_http_status(:ok)
      Nokogiri::HTML(response.body).css("#letters ol.letter_request").first
    end

    it "mostra o e-mail ao membro da comissao, sem campo para troca-lo" do
      sign_in @membro

      linha = linha_do_pedido

      expect(linha.css("input[type=email]")).to be_empty
      expect(linha.css("dd").map { |dd| dd.text.strip }).to include(antes)
      expect(linha.css("dd[title]").first["title"]).to eq(I18n.t("admissions.apply.edit.letter.email_locked"))
      expect(linha.css("input[name$='[name]'], input[name$='[telephone]']").size).to eq(2)
    end

    it "oferece ao membro da comissao o e-mail do pedido que ele acrescenta" do
      sign_in @membro
      linha_do_pedido

      modelo = Nokogiri::HTML(response.body).css("a.add-letter").first["data-association-insertion-template"]

      expect(Nokogiri::HTML(modelo).css("input[type=email]").size).to eq(1)
    end

    it "oferece o campo do e-mail na edicao total" do
      sign_in usuario(:role_administrador)

      expect(linha_do_pedido(override: true).css("input[type=email]").first["value"]).to eq(antes)
    end
  end
end
