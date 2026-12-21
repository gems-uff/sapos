# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A rota publica do recomendador so era percorrida pelo PUT valido dos fluxos
# de ponta a ponta (workflow_com_cartas_spec.rb). Sem cobertura (#720): abrir a
# carta (GET show), gravar carta invalida, codigo de acesso inexistente e
# processo fechado.
RSpec.describe "Carta de recomendacao pela rota publica", type: :request do
  before(:each) do
    @letter_template = FactoryBot.create(:form_template, name: "Carta", template_type: "Carta de Recomendação")
    @campo = FactoryBot.create(
      :form_field, form_template: @letter_template, name: "Avaliacao do candidato",
      configuration: { required: true }.to_json
    )
    @process = FactoryBot.create(
      :admission_process, simple_url: "mestrado-cartas", letter_template: @letter_template,
      start_date: Date.current - 10.days, end_date: Date.current + 10.days
    )
    application = FactoryBot.create(:admission_application, admission_process: @process, name: "Candidata Carta")
    @carta = FactoryBot.create(
      :letter_request, admission_application: application, name: "Recomendador Um",
      filled_form: FactoryBot.create(:filled_form, form_template: @letter_template, is_filled: false)
    )
  end

  def carta_path(token = @carta.access_token)
    admission_letter_path(admission_id: @process.simple_id, id: token)
  end

  def enviar(valor)
    put carta_path, params: {
      record: {
        name: @carta.name, email: @carta.email,
        filled_form_attributes: {
          id: @carta.filled_form.id, enable_submission: "1",
          fields_attributes: { "0" => { form_field_id: @campo.id, value: valor } },
        },
      },
    }
  end

  it "abre a carta com quem pediu, para quem e o campo do formulario" do
    get carta_path

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Candidata Carta")
    expect(response.body).to include("Recomendador Um")
    expect(response.body).to include("Avaliacao do candidato")
    expect(response.body).not_to include(I18n.t("admissions.letters.show.letter_sent"))
  end

  it "devolve a carta invalida na mesma tela, sem marca-la como enviada" do
    enviar("")

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("Avaliacao do candidato")
    expect(response.body).not_to include(I18n.t("admissions.letters.show.letter_sent"))
    expect(@carta.reload.filled_form.is_filled).to be(false)
  end

  # Controle do anterior: a mesma carta, com o campo preenchido, e aceita.
  it "aceita a carta valida e volta para a lista de processos" do
    enviar("Recomendo")

    expect(response).to redirect_to(admissions_path)
    expect(flash[:notice]).to eq(I18n.t("admissions.letters.update.success"))
    expect(@carta.reload.filled_form.is_filled).to be(true)
  end

  # O recomendador preenche a carta; o pedido e o template dela sao do
  # servidor. A carta valida vai na mesma requisicao, para a recusa do resto
  # nao ser so uma requisicao que falhou inteira.
  it "nao deixa o recomendador trocar o id do pedido nem o template da carta" do
    outro_template = FactoryBot.create(:form_template, name: "Outro", template_type: "Carta de Recomendação")
    id_do_pedido = @carta.id

    put carta_path, params: {
      record: {
        id: 987_654, name: @carta.name, email: @carta.email,
        filled_form_attributes: {
          id: @carta.filled_form.id, enable_submission: "1", form_template_id: outro_template.id,
          fields_attributes: { "0" => { form_field_id: @campo.id, value: "Recomendo" } },
        },
      },
    }

    expect(response).to redirect_to(admissions_path)
    expect(Admissions::LetterRequest.exists?(987_654)).to be(false)
    carta = Admissions::LetterRequest.find(id_do_pedido)
    expect(carta.filled_form.form_template).to eq(@letter_template)
    expect(carta.filled_form.is_filled).to be(true)
  end

  describe "anexo retido quando a carta e recusada" do
      before(:each) do
        @campo_arquivo = FactoryBot.create(
          :form_field, form_template: @letter_template, name: "Documento",
          field_type: Admissions::FormField::FILE
        )
      end

      def enviar_com_anexo(valor, envia: nil, cache: nil)
        entrada = { form_field_id: @campo_arquivo.id }
        if envia
          caminho = File.join(Dir.mktmpdir, envia)
          FileUtils.cp(Rails.root.join("spec", "fixtures", "user.png"), caminho)
          entrada[:file] = Rack::Test::UploadedFile.new(caminho, "image/png")
        end
        entrada[:file_ref] = cache if cache
        put carta_path, params: {
          record: {
            name: @carta.name, email: @carta.email,
            filled_form_attributes: {
              id: @carta.filled_form.id, enable_submission: "1",
              fields_attributes: {
                "0" => { form_field_id: @campo.id, value: valor },
                "1" => entrada,
              },
            },
          },
        }
      end

      def cache_do_anexo
        Nokogiri::HTML(response.body)
          .at_css("input[type=hidden][name$='[file_ref]']")&.[]("value")
      end

      it "devolve o anexo retido quando a carta e recusada" do
        enviar_com_anexo("", envia: "zz_carta.png")

        expect(@carta.reload.filled_form.is_filled).to be(false)
        expect(cache_do_anexo).to end_with(".png")
        expect(response.body).to include("zz_carta.png")
      end

      it "grava a carta reenviada so com a referencia ao anexo retido" do
        enviar_com_anexo("", envia: "zz_carta.png")
        cache = cache_do_anexo
        expect(cache).to be_present

        enviar_com_anexo("Recomendo", cache:)

        expect(response).to redirect_to(admissions_path)
        anexo = @carta.reload.filled_form.fields
          .find { |f| f.form_field_id == @campo_arquivo.id }
        expect(anexo.file.file.filename).to eq "zz_carta.png"
      end
    end

  # O que a tela manda e sempre o formulario da carta, com os campos dela. O
  # que chega de outro jeito nao veio da tela: nao pode virar pagina de erro
  # nem carta dada como enviada.
  describe "envio que a tela nao faz" do
    def enviar_cru(parametros)
      put carta_path, params: parametros, env: { "REMOTE_ADDR" => RouteProbe::REMOTE_ADDR }
    end

    {
      "sem o formulario" => {},
      "com texto solto no lugar do formulario" => { record: "abc" },
      "com lista no lugar do formulario" => { record: ["abc"] },
    }.each do |caso, parametros|
      it "devolve o recomendador a carta, #{caso}" do
        enviar_cru(parametros)

        expect(response).to redirect_to(carta_path)
        expect(flash[:alert]).to eq(I18n.t("errors.admissions.empty_submission"))
        expect(@carta.reload.filled_form.is_filled).to be(false)
      end
    end

    {
      "com lista no lugar dos campos da carta" => { record: { name: "a", filled_form_attributes: ["abc"] } },
      "com os campos da carta em formato que a tela nao manda" =>
        { record: { filled_form_attributes: { enable_submission: { a: "1" } } } },
      "sem os campos da carta" => { record: { x: "" } },
      "com a submissao do formulario desligada" => { record: { filled_form_attributes: { enable_submission: "0" } } },
      "com os campos da carta soltos, fora de uma lista" =>
        { record: { filled_form_attributes: { fields_attributes: { value: "Recomendo" } } } },
    }.each do |caso, parametros|
      it "confere a carta como a tela a mandaria, #{caso}" do
        enviar_cru(parametros)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include("Avaliacao do candidato")
        expect(@carta.reload.filled_form.is_filled).to be(false)
        expect(@carta.filled_form.form_template).to eq(@letter_template)
      end
    end
  end

  it "recusa codigo de acesso inexistente" do
    get carta_path("CODIGO-INEXISTENTE")

    expect(response).to redirect_to(admissions_path)
    expect(flash[:alert]).to eq(I18n.t("errors.admissions.invalid_letter"))
  end

  it "recusa a carta de processo fechado para inscricao e para edicao" do
    @process.update!(start_date: Date.current - 30.days, end_date: Date.current - 20.days, edit_date: Date.current - 10.days)

    get carta_path

    expect(response).to redirect_to(admissions_path)
    expect(flash[:alert]).to eq(I18n.t("errors.admissions.closed_process"))
  end
end
