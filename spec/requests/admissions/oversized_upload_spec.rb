# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A inscricao passa duas vezes pela validacao do mesmo arquivo: o assign_form
# chama valid?, e o save do apply_controller revalida pela cadeia de autosave. A
# checagem de tamanho nao pode mexer no registro: se apagasse o arquivo recusado
# (como fazia, com self.file = nil), a segunda passada nao acharia mais o que
# recusar, e a inscricao seria aceita com o anexo descartado, sem erro nenhum
# para o candidato.
RSpec.describe "Admissions oversized upload", type: :request do
  before(:each) do
    @template = FactoryBot.create(:form_template, name: "Inscrição")
    @field = FactoryBot.create(
      :form_field, form_template: @template, name: "Currículo",
      field_type: Admissions::FormField::FILE, configuration: "{}"
    )
    @process = FactoryBot.create(
      :admission_process, name: "Mestrado 2026.2",
      simple_url: "mestrado-arquivo-grande", form_template: @template,
      start_date: Time.zone.today - 10.days, end_date: Time.zone.today + 10.days,
      edit_date: Time.zone.today + 20.days
    )
  end

  def arquivo_de(bytes, nome = "curriculo")
    tmp = Tempfile.new([nome, ".pdf"])
    tmp.binmode
    tmp.write("0" * bytes)
    tmp.rewind
    Rack::Test::UploadedFile.new(tmp.path, "application/pdf")
  end

  def inscrever(arquivo)
    post admission_apply_index_path(admission_id: @process.simple_id), params: {
      commit: "Enviar inscrição",
      record: {
        name: "ZZ-TESTE Candidato", email: "zzteste@ic.uff.br",
        filled_form_attributes: {
          form_template_id: @template.id,
          enable_submission: "1",
          fields_attributes: {
            "0" => { form_field_id: @field.id, file: arquivo }
          }
        }
      }
    }
  end

  it "refuses a file above the configured limit" do
    CustomVariable.create!(variable: :max_upload_size_mb, value: "1")

    expect {
      inscrever(arquivo_de(2.megabytes))
    }.not_to change { Admissions::AdmissionApplication.count }
  end

  # Controle: dentro do limite a inscricao passa, com o arquivo preservado.
  # Sem ele, recusar toda inscricao com arquivo deixaria o exemplo acima verde.
  it "accepts a file within the configured limit" do
    CustomVariable.create!(variable: :max_upload_size_mb, value: "5")

    expect {
      inscrever(arquivo_de(1.megabyte))
    }.to change { Admissions::AdmissionApplication.count }.by(1)

    campo = Admissions::AdmissionApplication.last.filled_form.fields.first
    expect(campo.file).to be_present
  end

  # O arquivo recusado fica em cache no registro, e a tela o mostraria como
  # anexado: botao de remover e file_cache, que o envio seguinte nao aceita. A
  # tela volta com o campo como esta gravado e pede o arquivo de novo.
  describe "tela depois da recusa" do
    let(:aviso) { I18n.t("admissions.apply.edit.upload_notice") }
    let(:cache_preenchido) { /name="[^"]*\[file_(cache|ref)\]"[^>]*value="[^"]+"/ }

    before(:each) do
      CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
    end

    it "volta da inscricao nova sem o arquivo recusado e com o aviso" do
      inscrever(arquivo_de(2.megabytes))

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("não pode ser maior do que 1MB")
      expect(response.body).not_to include("remove-file-btn")
      expect(response.body).not_to match(cache_preenchido)
      expect(response.body).to include(aviso)
    end

    it "volta da edicao com o arquivo gravado, nao com o recusado" do
      inscrever(arquivo_de(100.kilobytes, "gravado"))
      application = Admissions::AdmissionApplication.last
      campo = application.filled_form.fields.first
      gravado = campo.file.identifier

      put admission_apply_path(admission_id: @process.simple_id, id: application.token), params: {
        record: {
          filled_form_attributes: {
            id: application.filled_form.id,
            enable_submission: "1",
            fields_attributes: {
              "0" => { id: campo.id, form_field_id: @field.id, file: arquivo_de(2.megabytes, "recusado") }
            }
          }
        }
      }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("não pode ser maior do que 1MB")
      expect(response.body).not_to match(cache_preenchido)
      expect(response.body).not_to include("recusado")
      expect(response.body).to include(aviso)
      expect(campo.reload.file.identifier).to eq(gravado)
    end
  end

  # A regra da tela que volta sem gravar: todo arquivo recebido naquele envio e
  # ainda nao gravado e descartado (o campo volta ao que esta gravado), e o
  # aviso de escolher o arquivo de novo aparece uma vez se, e so se, algum
  # arquivo foi descartado. Um exemplo por linha da tabela, na inscricao nova
  # (sem arquivo gravado) e na edicao (com arquivo gravado).
  describe "arquivo recebido e nao gravado, na inscricao" do
    def refs_na_tela
      Nokogiri::HTML(response.body)
        .css("input[type=hidden][name$='[file_ref]']").map { |i| i["value"] }.reject(&:blank?)
    end
    let(:aviso) { I18n.t("admissions.apply.edit.upload_notice") }
    let(:cache_preenchido) { /name="[^"]*\[file_(cache|ref)\]"[^>]*value="[^"]+"/ }

    before(:each) do
      @telefone = FactoryBot.create(
        :form_field, form_template: @template, name: "Telefone", order: 2,
        field_type: Admissions::FormField::STRING, configuration: { required: true }.to_json
      )
      CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
    end

    def campo_do_arquivo(application)
      application.filled_form.fields.find_by!(form_field_id: @field.id)
    end

    # O envio que a linha descreve para o campo de arquivo.
    def envio_do_arquivo(envio)
      case envio
      when :nada then {}
      when :dentro then { file: arquivo_de(200.kilobytes, "zzrecebido") }
      when :acima then { file: arquivo_de(2.megabytes, "zzrecebido") }
      when :remover then { remove_file: "1" }
      end
    end

    def inscrever_com(envio, telefone)
      post admission_apply_index_path(admission_id: @process.simple_id), params: {
        record: {
          name: "ZZ-TESTE Candidato", email: "zzteste@ic.uff.br",
          filled_form_attributes: {
            form_template_id: @template.id, enable_submission: "1",
            fields_attributes: {
              "0" => { form_field_id: @field.id }.merge(envio_do_arquivo(envio)),
              "1" => { form_field_id: @telefone.id, value: telefone },
            }
          }
        }
      }
    end

    def editar_com(application, envio, telefone)
      telefone_gravado = application.filled_form.fields.find_by!(form_field_id: @telefone.id)
      put admission_apply_path(admission_id: @process.simple_id, id: application.token), params: {
        record: {
          filled_form_attributes: {
            id: application.filled_form.id, enable_submission: "1",
            fields_attributes: {
              "0" => { id: campo_do_arquivo(application).id }.merge(envio_do_arquivo(envio)),
              "1" => { id: telefone_gravado.id, value: telefone },
            }
          }
        }
      }
    end

    # Inscricao gravada com arquivo. O arquivo e guardado pelo hash do
    # conteudo: o gravado e o recebido tem tamanhos diferentes.
    def inscricao_gravada
      inscrever_com(:nada, "2222-3333")
      application = Admissions::AdmissionApplication.last
      campo = campo_do_arquivo(application)
      campo.update!(file: arquivo_de(100.kilobytes, "zzgravado"))
      application
    end

    # linha, gravado, envio, telefone, desfecho esperado
    [
      ["linha 1: arquivo dentro do limite e aceito", true, :dentro, "2222-3333", :grava_novo],
      ["linha 1b: remover e aceito", true, :remover, "2222-3333", :grava_sem_arquivo],
      ["linha 2: arquivo acima do limite, sem gravado", false, :acima, "2222-3333", [:vazio, 1]],
      ["linha 3: arquivo acima do limite, com gravado", true, :acima, "2222-3333", [:gravado, 1]],
      ["linha 4: arquivo dentro, recusado por outro campo, sem gravado", false, :dentro, "", [:retido, 0]],
      ["linha 5: arquivo dentro, recusado por outro campo, com gravado", true, :dentro, "", [:retido, 0]],
      ["linha 6: nada, recusado por outro campo", true, :nada, "", [:gravado, 0]],
      ["linha 7: remover, recusado por outro campo", true, :remover, "", [:gravado, 0]],
      ["linha 8: arquivo acima e outro campo, dois erros, um aviso", true, :acima, "", [:gravado, 1]],
    ].each do |linha, gravado, envio, telefone, esperado|
      it linha do
        if gravado
          application = inscricao_gravada
          arquivo_gravado = campo_do_arquivo(application).file.identifier
          editar_com(application, envio, telefone)
        else
          expect { inscrever_com(envio, telefone) }.not_to change(Admissions::AdmissionApplication, :count)
        end

        case esperado
        when :grava_novo
          expect(response).to have_http_status(:redirect)
          expect(campo_do_arquivo(application).file).to be_present
          expect(campo_do_arquivo(application).file.identifier).not_to eq(arquivo_gravado)
        when :grava_sem_arquivo
          expect(response).to have_http_status(:redirect)
          expect(campo_do_arquivo(application).file).to be_blank
        else
          campo, avisos = esperado
          expect(response).to have_http_status(:ok)
          expect(response.body.scan(aviso).size).to eq(avisos)
          if campo == :retido
            # arquivo valido: gravado de vez e devolvido por referencia
            expect(refs_na_tela.size).to eq(1)
            expect(response.body).to include("zzrecebido")
            expect(response.body).to include("remove-file-btn")
            expect(campo_do_arquivo(application).file.identifier).to eq(arquivo_gravado) if gravado
          else
            expect(response.body).not_to match(cache_preenchido)
            expect(response.body).not_to include("zzrecebido")
            if campo == :gravado
              expect(response.body).to include("remove-file-btn")
              expect(campo_do_arquivo(application).file.identifier).to eq(arquivo_gravado)
            else
              expect(response.body).not_to include("remove-file-btn")
            end
          end
          if linha.start_with?("linha 8")
            html = Nokogiri::HTML(response.body)
            expect(html.css("#errorExplanation li").size).to be >= 3
          end
        end
      end
    end

    # A foto do aluno e a webcam: com a foto gravada, o widget manda
    # remove_file e um file[base64_contents] vazio (webcam aberta, nenhuma foto
    # tirada). O CarrierWave nao poe nada em cache, mas tira o gravado do campo
    # em memoria; a tela tem de voltar com a foto gravada e sem aviso (nada
    # foi para o cache).
    describe "foto gravada" do
      before(:each) do
        @foto = FactoryBot.create(
          :form_field, form_template: @template, name: "Foto", order: 3,
          field_type: Admissions::FormField::STUDENT_FIELD, configuration: { field: "photo" }.to_json
        )
      end

      def foto_gravada
        application = inscricao_gravada
        foto = application.filled_form.fields.find_or_initialize_by(form_field_id: @foto.id)
        tmp = Tempfile.new(["zzfoto", ".jpg"])
        tmp.binmode
        tmp.write("1" * 50_000)
        tmp.rewind
        foto.file = Rack::Test::UploadedFile.new(tmp.path, "image/jpeg")
        foto.save!
        application
      end

      def editar_foto(application, envio_foto)
        foto = application.filled_form.fields.find_by!(form_field_id: @foto.id)
        telefone = application.filled_form.fields.find_by!(form_field_id: @telefone.id)
        put admission_apply_path(admission_id: @process.simple_id, id: application.token), params: {
          record: {
            filled_form_attributes: {
              id: application.filled_form.id, enable_submission: "1",
              fields_attributes: {
                "0" => { id: campo_do_arquivo(application).id },
                "1" => { id: telefone.id, value: "" },
                "2" => { id: foto.id }.merge(envio_foto),
              }
            }
          }
        }
      end

      # Controle: so remover, sem o corpo vazio da webcam.
      it "linha 7: foto, so remover, recusado por outro campo, a tela mostra a gravada" do
        application = foto_gravada
        editar_foto(application, { remove_file: "true" })

        expect(response).to have_http_status(:ok)
        expect(response.body.scan("remove-file-btn").size).to eq(2)
        expect(response.body.scan(aviso).size).to eq(0)
      end

      it "linha 7b: foto, remover com a webcam aberta e sem foto, a tela mostra a gravada" do
        application = foto_gravada
        editar_foto(application, { remove_file: "true", file: { base64_contents: "", filename: "camera.jpg" } })

        expect(response).to have_http_status(:ok)
        expect(response.body.scan("remove-file-btn").size).to eq(2)
        expect(response.body.scan(aviso).size).to eq(0)
        expect(response.body).not_to match(cache_preenchido)
      end
    end
  end
end
