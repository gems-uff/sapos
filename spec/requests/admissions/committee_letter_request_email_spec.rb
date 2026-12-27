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

  # Remover o pedido e acrescentar outro dá no mesmo que trocar o e-mail: o
  # pedido novo recebe o link quando o candidato envia a inscrição de novo. A
  # lista dos pedidos ainda não respondidos tem, então, os mesmos donos do
  # e-mail. O telefone que segue junto mostra que a edição foi gravada.
  describe "a lista de pedidos" do
    def enviar(*cartas, edicao_total: false, **resto)
      put admission_application_path(@inscricao), xhr: true, params: {
        can_edit_override: (edicao_total ? "1" : ""),
        record: { letter_requests_attributes: cartas.each_with_index.to_h { |carta, i| [i.to_s, carta] }, **resto },
      }
    end

    # O parecer do membro, com o que a tela manda junto do formulário da
    # candidatura.
    def dar_parecer(inscricao, **resto)
      put admission_application_path(inscricao), xhr: true, params: { can_edit_override: "", record: {
        name: inscricao.name, **resto,
        evaluations_attributes: { "0" => {
          user_id: @membro.id, admission_phase_id: @fase.id,
          filled_form_attributes: {
            enable_submission: "1",
            fields_attributes: { "0" => { form_field_id: @fase.member_form.fields.first.id, value: "9" } },
          },
        } },
      } }
      expect(response).to have_http_status(:ok)
    end

    def parecer_gravado?(inscricao)
      inscricao.evaluations.find_by(user: @membro)&.filled_form&.is_filled || false
    end

    def existente(pedido = @pedido, **atributos)
      { id: pedido.id, name: pedido.name, email: pedido.email, telephone: "2199", **atributos }
    end

    def novo(**atributos)
      { name: "Outro Recomendador", email: depois, telephone: "2300", **atributos }
    end

    def enderecos
      @inscricao.reload.letter_requests.order(:id).pluck(:email)
    end

    def candidato_envia(*cartas)
      dado = @inscricao.filled_form.fields.first
      put admission_apply_path(admission_id: @processo.simple_id, id: @inscricao.token), params: { record: {
        filled_form_attributes: {
          id: @inscricao.filled_form.id, enable_submission: "1",
          fields_attributes: { "0" => { id: dado.id, form_field_id: dado.form_field_id, value: "dado" } },
        },
        letter_requests_attributes: cartas.each_with_index.to_h { |carta, i| [i.to_s, carta] },
      } }
    end

    def espera_lista_de_antes(telefone: "2199")
      expect(@inscricao.reload.letter_requests.pluck(:id, :email, :telephone)).to eq([[@pedido.id, antes, telefone]])
      expect(@enviadas).to be_empty
    end

    %i[role_administrador role_coordenacao role_secretaria].each do |papel|
      context "com #{papel}" do
        before(:each) do
          @usuario = usuario(papel)
          sign_in @usuario
        end

        it "remove e acrescenta na edicao total" do
          enviar(existente(_destroy: "1"), novo, edicao_total: true)

          expect(enderecos).to eq([depois])
        end

        it "nao remove nem acrescenta na edicao comum, de quem tambem e membro da comissao" do
          FactoryBot.create(:admission_committee_member, admission_committee: @comissao, user: @usuario)

          enviar(existente(_destroy: "1"), novo)

          espera_lista_de_antes
        end

        it "nao remove nem acrescenta quando o processo nao permite a edicao total" do
          @processo.update!(staff_can_edit: false)
          FactoryBot.create(:admission_committee_member, admission_committee: @comissao, user: @usuario)

          enviar(existente(_destroy: "1"), novo, edicao_total: true)

          espera_lista_de_antes
        end
      end
    end

    context "com o professor membro da comissao, na fase dela" do
      before(:each) { sign_in @membro }

      it "nao leva o link para o proprio endereco trocando um pedido por outro" do
        enviar(existente(_destroy: "1"), novo)
        espera_lista_de_antes

        sign_out @membro
        candidato_envia
        expect(@enviadas.map { |mensagem| mensagem[:to] }).to include(antes)
        expect(@enviadas.map { |mensagem| mensagem[:to] }).not_to include(depois)
      end

      ["1", "true"].each do |marca|
        it "nao remove com _destroy #{marca}, e grava o resto" do
          enviar(existente(_destroy: marca))

          espera_lista_de_antes
        end
      end

      it "nao remove o pedido que o envio omite, nem acrescenta o que manda no lugar" do
        enviar(novo, name: "Candidata Corrigida")

        expect(@inscricao.reload.name).to eq("Candidata Corrigida")
        espera_lista_de_antes(telefone: "2100")
      end

      it "nao remove nem acrescenta com os pedidos numa lista, e grava o resto" do
        put admission_application_path(@inscricao), xhr: true, params: {
          can_edit_override: "", record: { letter_requests_attributes: [existente(_destroy: "1"), novo] },
        }

        espera_lista_de_antes
      end

      { "sem id" => {}, "com id vazio" => { id: "" } }.each do |forma, id|
        it "nao acrescenta pedido #{forma}, e grava o resto" do
          enviar(existente, novo(**id))

          espera_lista_de_antes
        end
      end

      it "nao acrescenta nem mandando o parametro da edicao total" do
        enviar(existente(_destroy: "1"), novo, edicao_total: true)

        espera_lista_de_antes
      end

      it "nao alcanca o pedido de outra candidatura pelo id" do
        outra = create_application(@processo, name: "Outra", fields: { "Dado" => "dado" }, admission_phase: @fase)
        alheio = FactoryBot.create(:letter_request, admission_application: outra, name: "Alheio",
          email: "alheio@example.com", filled_form: FactoryBot.create(:filled_form, form_template: @carta))

        enviar(existente(alheio, _destroy: "1"))

        expect(alheio.reload.telephone).not_to eq("2199")
        espera_lista_de_antes(telefone: "2100")
      end

      it "grava o resto quando manda mais pedidos novos que o maximo" do
        enviar(existente, novo, novo, novo)

        espera_lista_de_antes
      end

      # A quantidade é cobrada de quem grava, seja quem for: a falta de carta,
      # quem corrige é a edição total.
      it "nao grava nada na candidatura com menos cartas que o minimo, e diz o motivo" do
        @processo.update!(min_letters: 2)

        dar_parecer(@inscricao, letter_requests_attributes: { "0" => existente })

        expect(response.body).to include("É necessário indicar ao menos 2 pessoas")
        expect(parecer_gravado?(@inscricao)).to be(false)
        espera_lista_de_antes(telefone: "2100")
      end

      it "nao remove a carta ja respondida de candidatura com menos cartas que o minimo" do
        @pedido.filled_form.update!(is_filled: true)
        @processo.update!(min_letters: 2)

        enviar(existente(_destroy: "1"))

        expect(response).to have_http_status(:ok)
        espera_lista_de_antes(telefone: "2100")
      end

      it "nao remove nem acrescenta na fase que nao deixa a comissao editar o candidato" do
        @fase.update!(can_edit_candidate: false)

        enviar(existente(_destroy: "1"), novo)

        espera_lista_de_antes(telefone: "2100")
      end
    end

    it "nao remove nem acrescenta com o professor que tem so pendencia de outra fase" do
      anterior = add_phase(@processo, 2)
      outro = professor_user("carta-email-anterior@ic.uff.br")
      Admissions::AdmissionPendency.create!(
        admission_application: @inscricao, admission_phase: anterior, user: outro,
        mode: Admissions::AdmissionPendency::MEMBER, status: Admissions::AdmissionPendency::OK
      )
      sign_in outro

      enviar(existente(_destroy: "1"), novo)

      expect(enderecos).to eq([antes])
    end

    it "nao altera nada com o professor fora da comissao" do
      sign_in professor_user("carta-email-fora@ic.uff.br")

      enviar(existente(_destroy: "1"), novo, edicao_total: true)

      expect(response).to have_http_status(:not_found)
      espera_lista_de_antes(telefone: "2100")
    end

    %i[role_aluno role_desconhecido].each do |papel|
      it "nao altera nada com #{papel}" do
        sign_in usuario(papel)

        enviar(existente(_destroy: "1"), novo, edicao_total: true)

        # A recusa do cancancan aparece como 500 (cancancan_denials_spec.rb).
        expect(response).to have_http_status(:internal_server_error)
        espera_lista_de_antes(telefone: "2100")
      end
    end

    it "nao altera nada sem login" do
      enviar(existente(_destroy: "1"), novo, edicao_total: true)

      expect(response).to have_http_status(:unauthorized)
      espera_lista_de_antes(telefone: "2100")
    end

    # Controles: o candidato muda a própria lista pela página pública, com a
    # quantidade conferida.
    it "o candidato continua removendo e acrescentando pela pagina da inscricao" do
      candidato_envia({ id: @pedido.id, name: @pedido.name, email: antes, _destroy: "1" }, novo)

      expect(enderecos).to eq([depois])
      expect(@enviadas.map { |mensagem| mensagem[:to] }).to include(depois)
    end

    it "o candidato continua sem poder enviar com menos cartas que o minimo" do
      @processo.update!(min_letters: 2)

      candidato_envia(existente)

      espera_lista_de_antes(telefone: "2100")
    end

    # A candidatura abaixo do mínimo que recebesse o parecer ficaria pronta para
    # consolidar, e a consolidação, que cobra a quantidade ao gravar cada uma,
    # pararia nela com as anteriores já aprovadas.
    describe "a consolidacao da fase com uma candidatura sem a carta que o processo exige" do
      before(:each) do
        administrador = usuario(:role_administrador)
        @seguinte = add_phase(@processo, 2)
        @sem_carta, @terceira = ["Sem Carta", "Terceira"].map do |nome|
          create_application(@processo, name: nome, fields: { "Dado" => "dado" }, admission_phase: @fase).tap do |outra|
            @fase.create_pendencies_for_candidate(outra)
          end
        end
        FactoryBot.create(:letter_request, admission_application: @terceira, name: "Outro",
          email: "outro@example.com", filled_form: FactoryBot.create(:filled_form, form_template: @carta))
        @processo.update!(min_letters: 1, start_date: Date.current - 20.days, end_date: Date.current - 5.days)

        sign_in @membro
        [@inscricao, @sem_carta, @terceira].each { |inscricao| dar_parecer(inscricao) }
        sign_out @membro
        sign_in administrador
      end

      def fases_e_situacoes
        [@inscricao, @sem_carta, @terceira].map { |inscricao| [inscricao.reload.admission_phase_id, inscricao.status] }
      end

      def consolidar
        post consolidate_phase_admission_process_path(@processo), params: { consolidate_phase_id: @fase.id }
      end

      it "grava so o parecer das que tem a carta" do
        expect([@inscricao, @sem_carta, @terceira].map { |inscricao| parecer_gravado?(inscricao) })
          .to eq([true, false, true])
      end

      it "parcial, leva adiante as que tem a carta e deixa a outra na fase" do
        consolidar

        expect(flash[:error]).to be_blank
        expect(fases_e_situacoes).to eq([[@seguinte.id, nil], [@fase.id, nil], [@seguinte.id, nil]])
      end

      it "nao parcial, recusa por pendencia sem mexer em nenhuma" do
        @processo.phases.find_by!(admission_phase: @fase).update!(partial_consolidation: false)

        consolidar

        expect(flash[:error]).to be_present
        expect(flash[:error]).not_to include("Erro ao consolidar fase")
        expect(fases_e_situacoes).to eq([[@fase.id, nil]] * 3)
      end
    end

    # Tirar a carta já respondida não leva link a ninguém enquanto a comissão
    # não acrescenta outra no lugar.
    describe "com a carta ja respondida" do
      before(:each) { @pedido.filled_form.update!(is_filled: true) }

      it "o membro da comissao continua removendo, e nao acrescenta outra no lugar" do
        sign_in @membro

        enviar(existente(_destroy: "1"), novo)

        expect(enderecos).to be_empty
        expect(@enviadas).to be_empty
      end

      it "a edicao total remove e acrescenta" do
        sign_in usuario(:role_administrador)

        enviar(existente(_destroy: "1"), novo, edicao_total: true)

        expect(enderecos).to eq([depois])
      end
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

    it "nao oferece ao membro da comissao remover o pedido nao respondido, nem acrescentar" do
      sign_in @membro

      expect(linha_do_pedido.css(".remove-letter")).to be_empty
      expect(Nokogiri::HTML(response.body).css("a.add-letter")).to be_empty
    end

    it "oferece ao membro da comissao remover o pedido ja respondido" do
      @pedido.filled_form.update!(is_filled: true)
      sign_in @membro

      expect(linha_do_pedido.css(".remove-letter a").size).to eq(1)
    end

    it "diz ao membro da comissao quem altera a lista de pedidos" do
      @processo.update!(min_letters: 2)
      sign_in @membro
      linha_do_pedido

      expect(Nokogiri::HTML(response.body).css("p.letter-list-locked").text)
        .to eq(I18n.t("admissions.apply.edit.letter.list_locked"))
    end

    it "nao mostra o aviso da lista na edicao total" do
      sign_in usuario(:role_administrador)
      linha_do_pedido(override: true)

      expect(Nokogiri::HTML(response.body).css("p.letter-list-locked")).to be_empty
    end

    it "nao abre ao membro da comissao linha em branco para a carta que falta" do
      @processo.update!(min_letters: 2)
      sign_in @membro
      linha_do_pedido

      expect(Nokogiri::HTML(response.body).css("#letters ol.letter_request").size).to eq(1)
      expect(response.body.scan("Carta de Recomendador").size).to eq(1)
    end

    it "oferece remover, acrescentar e a linha da carta que falta na edicao total" do
      @processo.update!(min_letters: 2)
      sign_in usuario(:role_administrador)

      expect(linha_do_pedido(override: true).css(".remove-letter a").size).to eq(1)
      pagina = Nokogiri::HTML(response.body)
      expect(pagina.css("a.add-letter").size).to eq(1)
      expect(pagina.css("#letters ol.letter_request").size).to eq(2)
    end

    # O envio que o navegador faria: os campos do formulário como vieram, com o
    # parecer preenchido.
    it "reenviada como veio pelo membro da comissao, grava o parecer e nao muda os pedidos" do
      respondido = pedido_de_carta(respondida: true)
      colunas = %i[id name email telephone access_token]
      pedidos = @inscricao.letter_requests.order(:id).pluck(*colunas)
      sign_in @membro
      linha_do_pedido
      formulario = Nokogiri::HTML(response.body).css("form").find { |form| form.css("#letters").any? }
      campos = formulario.css("input[name], textarea[name], select[name]").filter_map do |campo|
        next if %w[submit button file].include?(campo["type"])
        next if %w[checkbox radio].include?(campo["type"]) && !campo["checked"]
        valor = campo.name == "input" ? campo["value"] : (campo.at_css("option[selected]")&.[]("value") || campo.text)
        [campo["name"], valor.to_s]
      end
      nota = campos.find { |nome, _| nome =~ /evaluations_attributes.*\[value\]/ }
      nota[1] = "9"

      put admission_application_path(@inscricao), xhr: true,
        params: Rack::Utils.parse_nested_query(URI.encode_www_form(campos)).except("_method")

      expect(response).to have_http_status(:ok)
      avaliacao = @inscricao.evaluations.find_by!(user: @membro).filled_form
      expect([avaliacao.is_filled, avaliacao.fields.pluck(:value)]).to eq([true, ["9"]])
      expect(@inscricao.letter_requests.order(:id).pluck(*colunas)).to eq(pedidos)
      expect(respondido.reload.is_filled).to be(true)
      expect(@pedido.reload.is_filled).to be(false)
      expect(@enviadas).to be_empty
    end

    it "oferece o campo do e-mail na edicao total" do
      sign_in usuario(:role_administrador)

      expect(linha_do_pedido(override: true).css("input[type=email]").first["value"]).to eq(antes)
    end
  end
end
