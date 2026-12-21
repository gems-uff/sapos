# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A carta recusada volta na mesma tela. O arquivo recusado fica em cache no
# registro (a validacao nao o apaga, para o erro sobreviver a segunda passada),
# e a tela o mostraria como anexado: campo escondido, botao de remover e o
# file_cache, que o envio seguinte nao aceita. Quem recomenda reenviaria e a
# carta seria gravada sem o arquivo. A tela volta com os campos de arquivo como
# estao gravados e pede que o arquivo seja escolhido de novo, como a inscricao.
RSpec.describe "Carta com arquivo acima do limite", type: :request do
  before(:each) do
    @letter_template = FactoryBot.create(:form_template, name: "Carta", template_type: "Carta de Recomendação")
    @campo = FactoryBot.create(
      :form_field, form_template: @letter_template, name: "Carta em PDF",
      field_type: Admissions::FormField::FILE, configuration: "{}"
    )
    @process = FactoryBot.create(
      :admission_process, simple_url: "mestrado-carta-arquivo", letter_template: @letter_template,
      start_date: Date.current - 10.days, end_date: Date.current + 10.days
    )
    application = FactoryBot.create(:admission_application, admission_process: @process, name: "Candidata Carta")
    @carta = FactoryBot.create(
      :letter_request, admission_application: application, name: "Recomendador Um",
      filled_form: FactoryBot.create(:filled_form, form_template: @letter_template, is_filled: false)
    )
    CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
  end

  def carta_path
    admission_letter_path(admission_id: @process.simple_id, id: @carta.access_token)
  end

  def arquivo_de(bytes)
    tmp = Tempfile.new(["carta", ".pdf"])
    tmp.binmode
    tmp.write("0" * bytes)
    tmp.rewind
    Rack::Test::UploadedFile.new(tmp.path, "application/pdf")
  end

  def enviar(arquivo)
    put carta_path, params: {
      record: {
        name: @carta.name, email: @carta.email,
        filled_form_attributes: {
          id: @carta.filled_form.id, enable_submission: "1",
          fields_attributes: { "0" => { form_field_id: @campo.id, file: arquivo } },
        },
      },
    }
  end

  it "volta com o campo vazio e pede o arquivo de novo" do
    enviar(arquivo_de(2.megabytes))

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("não pode ser maior do que 1MB")
    expect(response.body).not_to include("remove-file-btn")
    expect(response.body).not_to match(/name="[^"]*\[file_(cache|ref)\]"[^>]*value="[^"]+"/)
    expect(response.body).to include(I18n.t("admissions.apply.edit.upload_notice"))
    expect(@carta.filled_form.reload.is_filled).to be(false)
  end

  # Controle: dentro do limite a carta e gravada com o arquivo. Sem ele, uma
  # tela que recusasse toda carta com arquivo deixaria o exemplo acima verde.
  it "grava a carta com o arquivo dentro do limite" do
    enviar(arquivo_de(512.kilobytes))

    expect(response).to redirect_to(admissions_path)
    campo = @carta.filled_form.reload.fields.find_by(form_field_id: @campo.id)
    expect(campo.file).to be_present
  end

  # A regra da tela que volta sem gravar, na carta: todo arquivo recebido
  # naquele envio e ainda nao gravado e descartado (o campo volta ao que esta
  # gravado), e o aviso de escolher o arquivo de novo aparece uma vez se, e so
  # se, algum arquivo foi descartado. Um exemplo por linha da tabela.
  describe "arquivo recebido e nao gravado, na carta" do
    def refs_na_tela
      Nokogiri::HTML(response.body)
        .css("input[type=hidden][name$='[file_ref]']").map { |i| i["value"] }.reject(&:blank?)
    end
    let(:aviso) { I18n.t("admissions.apply.edit.upload_notice") }
    let(:cache_preenchido) { /name="[^"]*\[file_(cache|ref)\]"[^>]*value="[^"]+"/ }

    before(:each) do
      @parecer = FactoryBot.create(
        :form_field, form_template: @letter_template, name: "Parecer", order: 2,
        field_type: Admissions::FormField::STRING, configuration: { required: true }.to_json
      )
      @arquivo = FactoryBot.create(
        :filled_form_field, filled_form: @carta.filled_form, form_field: @campo, value: nil
      )
      @texto = FactoryBot.create(
        :filled_form_field, filled_form: @carta.filled_form, form_field: @parecer, value: "Recomendo"
      )
    end

    def arquivo_nomeado(bytes, nome)
      tmp = Tempfile.new([nome, ".pdf"])
      tmp.binmode
      tmp.write("0" * bytes)
      tmp.rewind
      Rack::Test::UploadedFile.new(tmp.path, "application/pdf")
    end

    def envio_do_arquivo(envio)
      case envio
      when :nada then {}
      when :dentro then { file: arquivo_nomeado(200.kilobytes, "zzrecebido") }
      when :acima then { file: arquivo_nomeado(2.megabytes, "zzrecebido") }
      when :remover then { remove_file: "1" }
      end
    end

    def enviar_com(envio, parecer)
      put carta_path, params: {
        record: {
          name: @carta.name, email: @carta.email,
          filled_form_attributes: {
            id: @carta.filled_form.id, enable_submission: "1",
            fields_attributes: {
              "0" => { id: @arquivo.id }.merge(envio_do_arquivo(envio)),
              "1" => { id: @texto.id, value: parecer },
            },
          },
        },
      }
    end

    def campo_gravado
      Admissions::FilledFormField.find(@arquivo.id)
    end

    # linha, gravado, envio, parecer, desfecho esperado
    [
      ["linha 1: arquivo dentro do limite e aceito", true, :dentro, "Recomendo", :grava_novo],
      ["linha 1b: remover e aceito", true, :remover, "Recomendo", :grava_sem_arquivo],
      ["linha 2: arquivo acima do limite, sem gravado", false, :acima, "Recomendo", [:vazio, 1]],
      ["linha 3: arquivo acima do limite, com gravado", true, :acima, "Recomendo", [:gravado, 1]],
      ["linha 4: arquivo dentro, recusado por outro campo, sem gravado", false, :dentro, "", [:retido, 0]],
      ["linha 5: arquivo dentro, recusado por outro campo, com gravado", true, :dentro, "", [:retido, 0]],
      ["linha 6: nada, recusado por outro campo", true, :nada, "", [:gravado, 0]],
      ["linha 7: remover, recusado por outro campo", true, :remover, "", [:gravado, 0]],
      ["linha 8: arquivo acima e outro campo, dois erros, um aviso", true, :acima, "", [:gravado, 1]],
    ].each do |linha, gravado, envio, parecer, esperado|
      it linha do
        if gravado
          @arquivo.update!(file: arquivo_nomeado(100.kilobytes, "zzgravado"))
          arquivo_gravado = campo_gravado.file.identifier
        end

        enviar_com(envio, parecer)

        case esperado
        when :grava_novo
          expect(response).to redirect_to(admissions_path)
          expect(campo_gravado.file).to be_present
          expect(campo_gravado.file.identifier).not_to eq(arquivo_gravado)
        when :grava_sem_arquivo
          expect(response).to redirect_to(admissions_path)
          expect(campo_gravado.file).to be_blank
        else
          estado, avisos = esperado
          expect(response).to have_http_status(:ok)
          expect(response.body.scan(aviso).size).to eq(avisos)
          expect(@carta.filled_form.reload.is_filled).to be(false)
          if estado == :retido
            expect(refs_na_tela.size).to eq(1)
            expect(response.body).to include("zzrecebido")
            expect(response.body).to include("remove-file-btn")
            if gravado
              expect(campo_gravado.file.identifier).to eq(arquivo_gravado)
            else
              expect(campo_gravado.file).to be_blank
            end
          else
            expect(response.body).not_to match(cache_preenchido)
            expect(response.body).not_to include("zzrecebido")
            if estado == :gravado
              expect(response.body).to include("remove-file-btn")
              expect(campo_gravado.file.identifier).to eq(arquivo_gravado)
            else
              expect(response.body).not_to include("remove-file-btn")
              expect(campo_gravado.file).to be_blank
            end
          end
          if linha.start_with?("linha 8")
            expect(Nokogiri::HTML(response.body).css("#errorExplanation li").size).to be >= 3
          end
        end
      end
    end

    # A foto do aluno e a webcam: com a foto gravada, o widget manda
    # remove_file e um file[base64_contents] vazio (webcam aberta, nenhuma foto
    # tirada). O CarrierWave nao poe nada em cache, mas tira o gravado do campo
    # em memoria; a tela tem de voltar com a foto gravada e sem aviso.
    describe "foto gravada" do
      before(:each) do
        @foto = FactoryBot.create(
          :form_field, form_template: @letter_template, name: "Foto", order: 3,
          field_type: Admissions::FormField::STUDENT_FIELD, configuration: { field: "photo" }.to_json
        )
        @arquivo.update!(file: arquivo_nomeado(100.kilobytes, "zzgravado"))
        tmp = Tempfile.new(["zzfoto", ".jpg"])
        tmp.binmode
        tmp.write("1" * 50_000)
        tmp.rewind
        @foto_gravada = FactoryBot.create(
          :filled_form_field, filled_form: @carta.filled_form, form_field: @foto, value: nil,
          file: Rack::Test::UploadedFile.new(tmp.path, "image/jpeg")
        )
      end

      def editar_foto(envio_foto)
        put carta_path, params: {
          record: {
            name: @carta.name, email: @carta.email,
            filled_form_attributes: {
              id: @carta.filled_form.id, enable_submission: "1",
              fields_attributes: {
                "0" => { id: @arquivo.id },
                "1" => { id: @texto.id, value: "" },
                "2" => { id: @foto_gravada.id }.merge(envio_foto),
              },
            },
          },
        }
      end

      # Controle: so remover, sem o corpo vazio da webcam.
      it "linha 7: foto, so remover, recusado por outro campo, a tela mostra a gravada" do
        editar_foto({ remove_file: "true" })

        expect(response).to have_http_status(:ok)
        expect(response.body.scan("remove-file-btn").size).to eq(2)
        expect(response.body.scan(aviso).size).to eq(0)
      end

      it "linha 7b: foto, remover com a webcam aberta e sem foto, a tela mostra a gravada" do
        editar_foto({ remove_file: "true", file: { base64_contents: "", filename: "camera.jpg" } })

        expect(response).to have_http_status(:ok)
        expect(response.body.scan("remove-file-btn").size).to eq(2)
        expect(response.body.scan(aviso).size).to eq(0)
        expect(response.body).not_to match(cache_preenchido)
      end
    end
  end
end
