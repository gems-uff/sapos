# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# O formulario de fase que o candidato preenche volta na mesma tela quando o
# servidor recusa o envio. O arquivo recusado fica em cache no registro (a
# validacao nao o apaga, para o erro sobreviver a segunda passada), e a tela o
# mostraria como anexado: botao de remover e file_cache, que o envio seguinte
# nao aceita. A tela volta com os campos de arquivo como estao gravados e pede
# que o arquivo seja escolhido de novo, como no formulario de inscricao.
RSpec.describe "Formulario de fase do candidato com arquivo acima do limite", type: :request do
  include AdmissionsScenarioHelpers

  before(:each) do
    template = create_admission_template("Inscricao", { "Nome social" => Admissions::FormField::STRING })
    @process = FactoryBot.create(
      :admission_process, name: "Mestrado", simple_url: "fase-arquivo-#{SecureRandom.hex(4)}",
      form_template: template, start_date: Date.current - 40.days,
      end_date: Date.current - 10.days, edit_date: Date.current - 5.days
    )
    @phase = add_phase(@process, 1,
      candidate_form: create_admission_template("Documentos", {
        "Comprovante" => Admissions::FormField::FILE
      })
    )
    @application = create_application(@process, admission_phase: @phase, fields: { "Nome social" => "Ana" })
    @candidate = create_phase_result(
      @application, @phase, Admissions::AdmissionPhaseResult::CANDIDATE,
      filled: false, fields: { "Comprovante" => "" }
    )
    CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
  end

  def campo
    @candidate.filled_form.fields.joins(:form_field).find_by!(form_field: { name: "Comprovante" })
  end

  def arquivo_de(bytes)
    tmp = Tempfile.new(["comprovante", ".pdf"])
    tmp.binmode
    tmp.write("0" * bytes)
    tmp.rewind
    Rack::Test::UploadedFile.new(tmp.path, "application/pdf")
  end

  def enviar(arquivo)
    put admission_apply_path(admission_id: @process.simple_id, id: @application.token), params: { record: {
      results_attributes: { "0" => {
        id: @candidate.id, admission_phase_id: @phase.id,
        mode: Admissions::AdmissionPhaseResult::CANDIDATE,
        filled_form_attributes: {
          id: @candidate.filled_form.id, enable_submission: "1",
          fields_attributes: { "0" => { id: campo.id, file: arquivo } }
        }
      } }
    } }
  end

  it "volta com o campo vazio e pede o arquivo de novo" do
    enviar(arquivo_de(2.megabytes))

    expect(response).to have_http_status(:ok)
    expect(response.body).to include("não pode ser maior do que 1MB")
    expect(response.body).not_to include("remove-file-btn")
    expect(response.body).not_to match(/name="[^"]*\[file_(cache|ref)\]"[^>]*value="[^"]+"/)
    expect(response.body).to include(I18n.t("admissions.apply.edit.upload_notice"))
  end

  # Controle: dentro do limite o arquivo e gravado. Sem ele, uma tela que
  # recusasse todo envio com arquivo deixaria o exemplo acima verde.
  it "grava o arquivo dentro do limite" do
    enviar(arquivo_de(512.kilobytes))

    expect(response).to have_http_status(:redirect)
    expect(campo.file).to be_present
  end

  # A regra da tela que volta sem gravar, no formulario de fase: todo arquivo
  # recebido naquele envio e ainda nao gravado e descartado (o campo volta ao
  # que esta gravado), e o aviso de escolher o arquivo de novo aparece uma vez
  # se, e so se, algum arquivo foi descartado. Um exemplo por linha da tabela.
  describe "arquivo recebido e nao gravado, no formulario de fase" do
    def refs_na_tela
      Nokogiri::HTML(response.body)
        .css("input[type=hidden][name$='[file_ref]']").map { |i| i["value"] }.reject(&:blank?)
    end
    let(:aviso) { I18n.t("admissions.apply.edit.upload_notice") }
    let(:cache_preenchido) { /name="[^"]*\[file_(cache|ref)\]"[^>]*value="[^"]+"/ }

    before(:each) do
      FactoryBot.create(
        :form_field, form_template: @phase.candidate_form, name: "Telefone", order: 2,
        field_type: Admissions::FormField::STRING, configuration: { required: true }.to_json
      )
      fill_fields(@candidate.filled_form, { "Telefone" => "1234" })
    end

    def telefone
      @candidate.filled_form.fields.joins(:form_field).find_by!(form_field: { name: "Telefone" })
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

    def enviar_com(envio, valor_telefone)
      put admission_apply_path(admission_id: @process.simple_id, id: @application.token), params: { record: {
        results_attributes: { "0" => {
          id: @candidate.id, admission_phase_id: @phase.id,
          mode: Admissions::AdmissionPhaseResult::CANDIDATE,
          filled_form_attributes: {
            id: @candidate.filled_form.id, enable_submission: "1",
            fields_attributes: {
              "0" => { id: campo.id }.merge(envio_do_arquivo(envio)),
              "1" => { id: telefone.id, value: valor_telefone },
            }
          }
        } }
      } }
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
    ].each do |linha, gravado, envio, valor_telefone, esperado|
      it linha do
        if gravado
          campo.update!(value: nil, file: arquivo_nomeado(100.kilobytes, "zzgravado"))
          arquivo_gravado = campo.file.identifier
        end

        enviar_com(envio, valor_telefone)

        case esperado
        when :grava_novo
          expect(response).to have_http_status(:redirect)
          expect(campo.file).to be_present
          expect(campo.file.identifier).not_to eq(arquivo_gravado)
        when :grava_sem_arquivo
          expect(response).to have_http_status(:redirect)
          expect(campo.file).to be_blank
        else
          estado, avisos = esperado
          expect(response).to have_http_status(:ok)
          expect(response.body.scan(aviso).size).to eq(avisos)
          if estado == :retido
            expect(refs_na_tela.size).to eq(1)
            expect(response.body).to include("zzrecebido")
            expect(response.body).to include("remove-file-btn")
            if gravado
              expect(campo.file.identifier).to eq(arquivo_gravado)
            else
              expect(campo.file).to be_blank
            end
          else
            expect(response.body).not_to match(cache_preenchido)
            expect(response.body).not_to include("zzrecebido")
            if estado == :gravado
              expect(response.body).to include("remove-file-btn")
              expect(campo.file.identifier).to eq(arquivo_gravado)
            else
              expect(response.body).not_to include("remove-file-btn")
              expect(campo.file).to be_blank
            end
          end
          if linha.start_with?("linha 8")
            expect(Nokogiri::HTML(response.body).css("#errorExplanation li").size).to be >= 3
          end
        end
      end
    end

    # Inscricao e fase editaveis pelo candidato: o arquivo dentro do limite no
    # formulario de fase tambem e descartado quando o da inscricao e recusado.
    it "linha 10: inscricao acima do limite e fase dentro, a inscricao e descartada e a fase retida" do
      curriculo = FactoryBot.create(
        :form_field, form_template: @process.form_template, name: "Curriculo", order: 2,
        field_type: Admissions::FormField::FILE, configuration: "{}"
      )
      @phase.update!(candidate_can_edit: true)
      fill_fields(@application.filled_form, { "Curriculo" => "" })
      principal = @application.filled_form.fields.find_by!(form_field_id: curriculo.id)

      put admission_apply_path(admission_id: @process.simple_id, id: @application.token), params: { record: {
        filled_form_attributes: {
          id: @application.filled_form.id, enable_submission: "1",
          fields_attributes: { "0" => { id: principal.id, file: arquivo_nomeado(2.megabytes, "zzprincipal") } }
        },
        results_attributes: { "0" => {
          id: @candidate.id, admission_phase_id: @phase.id,
          mode: Admissions::AdmissionPhaseResult::CANDIDATE,
          filled_form_attributes: {
            id: @candidate.filled_form.id, enable_submission: "1",
            fields_attributes: {
              "0" => { id: campo.id, file: arquivo_nomeado(200.kilobytes, "zzfase") },
              "1" => { id: telefone.id, value: "2222-3333" },
            }
          }
        } }
      } }

      expect(response).to have_http_status(:ok)
      expect(response.body).to include("não pode ser maior do que 1MB")
      expect(response.body.scan(aviso).size).to eq(1)
      expect(refs_na_tela.size).to eq(1)
      expect(response.body).to include("zzfase")
      expect(response.body).not_to include("zzprincipal")
      expect(response.body).to include("remove-file-btn")
      expect([principal.reload.file, campo.file]).to all(be_blank)
    end

    # A foto do aluno e a webcam: com a foto gravada, o widget manda
    # remove_file e um file[base64_contents] vazio (webcam aberta, nenhuma foto
    # tirada). O CarrierWave nao poe nada em cache, mas tira o gravado do campo
    # em memoria; a tela tem de voltar com a foto gravada e sem aviso.
    describe "foto gravada" do
      before(:each) do
        @foto = FactoryBot.create(
          :form_field, form_template: @phase.candidate_form, name: "Foto", order: 3,
          field_type: Admissions::FormField::STUDENT_FIELD, configuration: { field: "photo" }.to_json
        )
        campo.update!(value: nil, file: arquivo_nomeado(100.kilobytes, "zzgravado"))
        foto = @candidate.filled_form.fields.find_or_initialize_by(form_field_id: @foto.id)
        tmp = Tempfile.new(["zzfoto", ".jpg"])
        tmp.binmode
        tmp.write("1" * 50_000)
        tmp.rewind
        foto.file = Rack::Test::UploadedFile.new(tmp.path, "image/jpeg")
        foto.save!
      end

      def editar_foto(envio_foto)
        foto = @candidate.filled_form.fields.find_by!(form_field_id: @foto.id)
        put admission_apply_path(admission_id: @process.simple_id, id: @application.token), params: { record: {
          results_attributes: { "0" => {
            id: @candidate.id, admission_phase_id: @phase.id,
            mode: Admissions::AdmissionPhaseResult::CANDIDATE,
            filled_form_attributes: {
              id: @candidate.filled_form.id, enable_submission: "1",
              fields_attributes: {
                "0" => { id: campo.id },
                "1" => { id: telefone.id, value: "" },
                "2" => { id: foto.id }.merge(envio_foto),
              }
            }
          } }
        } }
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
