# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

# A tela interna da candidatura volta sem gravar quando o envio e recusado.
# Todo arquivo recebido naquele envio e ainda nao gravado e descartado, em
# todos os formularios (o campo volta ao que esta gravado), e o aviso de
# escolher o arquivo de novo aparece uma vez, no topo dos formularios, se, e so
# se, algum arquivo foi descartado. Vale nos dois modos da tela: a edicao
# total e o comite. Em cada modo ha dois formularios editaveis com campo de
# arquivo, A (desenhado primeiro) e B; A tem tambem o campo obrigatorio "Obs".
RSpec.describe "Tela interna da candidatura com arquivo recebido e nao gravado", type: :request do
  include AdmissionsScenarioHelpers

  let(:aviso) { I18n.t("admissions.apply.edit.upload_notice") }
  let(:cache_preenchido) { /name="[^"]*\[file_cache\]"[^>]*value="[^"]+"/ }

  def arquivo_de(bytes, nome)
    tmp = Tempfile.new([nome, ".pdf"])
    tmp.binmode
    tmp.write("0" * bytes)
    tmp.rewind
    Rack::Test::UploadedFile.new(tmp.path, "application/pdf")
  end

  def envio_do_arquivo(envio, nome)
    case envio
    when :nada then {}
    when :dentro then { file: arquivo_de(200.kilobytes, nome) }
    when :acima then { file: arquivo_de(2.megabytes, nome) }
    when :remover then { remove_file: "1" }
    end
  end

  def campo(filled_form, nome)
    filled_form.fields.joins(:form_field).find_by!(form_field: { name: nome })
  end

  # Edicao total: A e o formulario de inscricao, B o de candidato da fase.
  def monta_edicao_total(com_obs:)
    @user = create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.recusa@ic.uff.br", "Adm")
    sign_in @user
    template = create_admission_template("Inscricao", {
      "Curriculo" => Admissions::FormField::FILE,
      "Obs" => { field_type: Admissions::FormField::STRING, configuration: { required: true } },
    })
    @process = FactoryBot.create(:admission_process, name: "Mestrado", staff_can_edit: true,
      simple_url: "interna-#{SecureRandom.hex(4)}", form_template: template,
      start_date: Date.current - 40.days, end_date: Date.current - 10.days, edit_date: Date.current - 5.days)
    @phase = add_phase(@process, 1,
      candidate_form: create_admission_template("Documentos", { "Comprovante" => Admissions::FormField::FILE }))
    fields = { "Curriculo" => "" }
    fields["Obs"] = "ok" if com_obs
    @application = create_application(@process, admission_phase: @phase, fields:)
    @result = create_phase_result(@application, @phase, Admissions::AdmissionPhaseResult::CANDIDATE,
      filled: false, fields: { "Comprovante" => "" })
    @form_a = @application.filled_form
    @form_b = @result.filled_form
    @nomes = ["Curriculo", "Comprovante"]
    @abrir = { override: true }
  end

  # Comite: A e o formulario compartilhado da fase, B a avaliacao do membro.
  def monta_comite(com_obs:)
    @user = create_confirmed_user([FactoryBot.create(:role_administrador)], "adm.recusa@ic.uff.br", "Adm")
    sign_in @user
    template = create_admission_template("Inscricao", { "Nome social" => Admissions::FormField::STRING })
    @process = FactoryBot.create(:admission_process, name: "Mestrado", staff_can_edit: true,
      simple_url: "comite-#{SecureRandom.hex(4)}", form_template: template,
      start_date: Date.current - 40.days, end_date: Date.current - 10.days, edit_date: Date.current - 5.days)
    @phase = add_phase(@process, 1,
      shared_form: create_admission_template("Compartilhado", {
        "Parecer" => Admissions::FormField::FILE,
        "Obs" => { field_type: Admissions::FormField::STRING, configuration: { required: true } },
      }),
      member_form: create_admission_template("Avaliacao", { "Planilha" => Admissions::FormField::FILE }))
    add_committee(@phase, [@user])
    @application = create_application(@process, admission_phase: @phase, fields: { "Nome social" => "Ana" })
    fields = { "Parecer" => "" }
    fields["Obs"] = "ok" if com_obs
    @result = create_phase_result(@application, @phase, Admissions::AdmissionPhaseResult::SHARED,
      filled: false, fields:)
    @evaluation = create_evaluation(@application, @phase, @user, fields: { "Planilha" => "" })
    FactoryBot.create(:admission_pendency, admission_application: @application, admission_phase: @phase,
      user: @user, mode: Admissions::AdmissionPendency::MEMBER)
    @form_a = @result.filled_form
    @form_b = @evaluation.filled_form
    @nomes = ["Parecer", "Planilha"]
    @abrir = {}
  end

  def monta(modo, com_obs: true)
    modo == :edicao_total ? monta_edicao_total(com_obs:) : monta_comite(com_obs:)
    @modo = modo
  end

  def campo_a
    campo(@form_a, @nomes[0])
  end

  def campo_b
    campo(@form_b, @nomes[1])
  end

  def form_params(filled_form, fields)
    { id: filled_form.id, enable_submission: "1", fields_attributes: fields }
  end

  def enviar(a: :nada, b: :nada, obs: "ok", name: nil)
    fields_a = { "0" => { id: campo_a.id }.merge(envio_do_arquivo(a, "zzrecebidoa")),
                 "1" => { id: campo(@form_a, "Obs").id, value: obs } }
    fields_b = { "0" => { id: campo_b.id }.merge(envio_do_arquivo(b, "zzrecebidob")) }
    record = if @modo == :edicao_total
      {
        filled_form_attributes: form_params(@form_a, fields_a),
        results_attributes: { "0" => {
          id: @result.id, admission_phase_id: @phase.id, mode: Admissions::AdmissionPhaseResult::CANDIDATE,
          filled_form_attributes: form_params(@form_b, fields_b)
        } },
      }
    else
      {
        results_attributes: { "0" => {
          id: @result.id, admission_phase_id: @phase.id, mode: Admissions::AdmissionPhaseResult::SHARED,
          filled_form_attributes: form_params(@form_a, fields_a)
        } },
        evaluations_attributes: { "0" => {
          id: @evaluation.id, admission_phase_id: @phase.id, user_id: @user.id,
          filled_form_attributes: form_params(@form_b, fields_b)
        } },
      }
    end
    record[:name] = name if name
    extra = @modo == :edicao_total ? { can_edit_override: "1", override: "1" } : {}
    put admission_application_path(@application), params: extra.merge(record:)
  end

  def grava_em_a
    campo_a.update!(value: nil, file: arquivo_de(100.kilobytes, "zzgravado"))
    campo_a.file.identifier
  end

  # I1: nenhum arquivo recebido volta em cache nem e mostrado como anexado.
  def nada_recebido_volta
    expect(response).to have_http_status(:ok)
    expect(response.body).not_to match(cache_preenchido)
    expect(response.body).not_to include("zzrecebido")
  end

  [:edicao_total, :comite].each do |modo|
    describe "em #{modo.to_s.tr("_", " ")}" do
      describe "com os campos preenchidos" do
        before(:each) do
          monta(modo)
          CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
        end

        it "linha 1: arquivo dentro do limite e gravado" do
          gravado = grava_em_a

          enviar(a: :dentro)

          expect(response).to have_http_status(:redirect)
          expect(campo_a.file).to be_present
          expect(campo_a.file.identifier).not_to eq(gravado)
        end

        it "linha 1b: remover e aceito" do
          grava_em_a

          enviar(a: :remover)

          expect(response).to have_http_status(:redirect)
          expect(campo_a.file).to be_blank
        end

        it "linha 15: arquivo acima do limite, sem gravado" do
          enviar(a: :acima)

          nada_recebido_volta
          expect(response.body).to include("não pode ser maior do que 1MB")
          expect(response.body).not_to include("remove-file-btn")
          expect(response.body.scan(aviso).size).to eq(1)
          expect(campo_a.file).to be_blank
        end

        it "linha 15: arquivo dentro do limite com outro erro, com gravado" do
          gravado = grava_em_a

          enviar(a: :dentro, obs: "")

          nada_recebido_volta
          expect(response.body).to include("remove-file-btn")
          expect(response.body.scan(aviso).size).to eq(1)
          expect(campo_a.file.identifier).to eq(gravado)
        end

        it "linha 16: A acima do limite e B dentro, os dois voltam vazios" do
          enviar(a: :acima, b: :dentro)

          nada_recebido_volta
          expect(response.body).to include("não pode ser maior do que 1MB")
          expect(response.body).not_to include("remove-file-btn")
          expect(response.body.scan(aviso).size).to eq(1)
          expect([campo_a.file, campo_b.file]).to all(be_blank)
        end

        it "linha 16: A dentro e B acima do limite, os dois voltam vazios" do
          enviar(a: :dentro, b: :acima)

          nada_recebido_volta
          expect(response.body).to include("não pode ser maior do que 1MB")
          expect(response.body).not_to include("remove-file-btn")
          expect(response.body.scan(aviso).size).to eq(1)
          expect([campo_a.file, campo_b.file]).to all(be_blank)
        end

        it "linha 17: nada, recusado por outro campo, sem aviso" do
          gravado = grava_em_a

          enviar(obs: "")

          nada_recebido_volta
          expect(response.body).to include("errorExplanation")
          expect(response.body).to include("remove-file-btn")
          expect(response.body).not_to include(aviso)
          expect(campo_a.file.identifier).to eq(gravado)
        end
      end

      # A foto do aluno e a webcam: com a foto gravada, o widget manda
      # remove_file e um file[base64_contents] vazio (webcam aberta, nenhuma
      # foto tirada). O CarrierWave nao poe nada em cache, mas tira o gravado
      # do campo em memoria; a tela tem de voltar com a foto gravada e sem aviso.
      describe "com a foto gravada" do
        before(:each) do
          monta(modo)
          CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
          @foto = FactoryBot.create(
            :form_field, form_template: @form_a.form_template, name: "Foto", order: 9,
            field_type: Admissions::FormField::STUDENT_FIELD, configuration: { field: "photo" }.to_json
          )
          tmp = Tempfile.new(["zzfoto", ".jpg"])
          tmp.binmode
          tmp.write("1" * 50_000)
          tmp.rewind
          @foto_gravada = @form_a.fields.build(form_field: @foto)
          @foto_gravada.file = Rack::Test::UploadedFile.new(tmp.path, "image/jpeg")
          @foto_gravada.save!
          grava_em_a
        end

        def enviar_foto(envio_foto)
          fields_a = { "0" => { id: campo_a.id },
                       "1" => { id: campo(@form_a, "Obs").id, value: "" },
                       "2" => { id: @foto_gravada.id }.merge(envio_foto) }
          record = if @modo == :edicao_total
            { filled_form_attributes: form_params(@form_a, fields_a) }
          else
            { results_attributes: { "0" => {
              id: @result.id, admission_phase_id: @phase.id, mode: Admissions::AdmissionPhaseResult::SHARED,
              filled_form_attributes: form_params(@form_a, fields_a)
            } } }
          end
          extra = @modo == :edicao_total ? { can_edit_override: "1", override: "1" } : {}
          put admission_application_path(@application), params: extra.merge(record:)
        end

        # Controle: so remover, sem o corpo vazio da webcam.
        it "linha 7: foto, so remover, recusado por outro campo, a tela mostra a gravada" do
          enviar_foto({ remove_file: "true" })

          nada_recebido_volta
          expect(response.body.scan("remove-file-btn").size).to eq(2)
          expect(response.body).not_to include(aviso)
        end

        it "linha 7b: foto, remover com a webcam aberta e sem foto, a tela mostra a gravada" do
          enviar_foto({ remove_file: "true", file: { base64_contents: "", filename: "camera.jpg" } })

          nada_recebido_volta
          expect(response.body.scan("remove-file-btn").size).to eq(2)
          expect(response.body).not_to include(aviso)
        end
      end

      # O formulario tem campo obrigatorio ainda sem linha: a candidatura nao
      # e valida, mas abrir a edicao nao recebeu arquivo nenhum.
      it "linha 18: abrir a edicao nao mostra o aviso" do
        monta(modo, com_obs: false)

        get edit_admission_application_path(@application, @abrir)

        expect(response).to have_http_status(:ok)
        expect(response.body).to include(@nomes[1])
        expect(response.body).not_to include(aviso)
      end
    end
  end

  # Nome acima da coluna: a recusa tem de vir da validacao, que a tela sabe
  # tratar (descarta o arquivo e avisa); o erro do banco vem depois dela e
  # deixaria o arquivo novo na tela como se estivesse anexado.
  describe "nome acima do tamanho da coluna, com arquivo trocado no mesmo envio" do
    before(:each) do
      monta(:edicao_total)
      CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
    end

    it "a validacao recusa: arquivo novo fora da tela, aviso de reenvio" do
      gravado = grava_em_a

      enviar(a: :dentro, name: "Z" * 300)

      nada_recebido_volta
      expect(response.body).to include("remove-file-btn")
      expect(response.body).not_to include("Data too long")
      expect(response.body).to include(
        Admissions::AdmissionApplication.human_attribute_name(:name) + " " +
        I18n.t("errors.messages.too_long", count: 255)
      )
      expect(response.body.scan(aviso).size).to eq(1)
      expect(campo_a.reload.file.identifier).to eq(gravado)
    end

    # Controle: com 255 caracteres o mesmo envio e gravado.
    it "nome de 255 caracteres e gravado com o arquivo novo" do
      gravado = grava_em_a

      enviar(a: :dentro, name: "Z" * 255)

      expect(response).to have_http_status(:redirect)
      expect(@application.reload.name).to eq("Z" * 255)
      expect(campo_a.reload.file.identifier).not_to eq(gravado)
    end
  end

  # O formulario de ranking que a edicao total envia fica no alvo da
  # associacao rankings; a tela desenha os rankings lidos de novo do banco.
  describe "ranking pela edicao total" do
    before(:each) do
      monta(:edicao_total)
      ranking = FactoryBot.create(:ranking_config, name: "Ranking #{SecureRandom.hex(3)}")
      FactoryBot.create(
        :form_field, form_template: ranking.form_template, name: "Anexo do ranking",
        field_type: Admissions::FormField::FILE, configuration: "{}"
      )
      FactoryBot.create(:admission_process_ranking, admission_process: @process, ranking_config: ranking, order: 1)
      @ranking = Admissions::AdmissionRankingResult.create!(admission_application: @application, ranking_config: ranking)
      @ranking.filled_form.update!(is_filled: true)
      fill_fields(@ranking.filled_form, { "Anexo do ranking" => { file: arquivo_de(100.kilobytes, "zzgravado") } })
      CustomVariable.create!(variable: :max_upload_size_mb, value: "1")
    end

    def anexo_do_ranking
      campo(@ranking.filled_form, "Anexo do ranking")
    end

    def enviar_ranking(bytes)
      put admission_application_path(@application), params: { can_edit_override: "1", override: "1", record: {
        rankings_attributes: { "0" => {
          id: @ranking.id,
          filled_form_attributes: form_params(@ranking.filled_form, {
            "0" => { id: anexo_do_ranking.id, file: arquivo_de(bytes, "zzrecebido") }
          })
        } }
      } }
    end

    it "arquivo acima do limite: volta com o gravado e com o aviso" do
      gravado = anexo_do_ranking.file.identifier

      enviar_ranking(2.megabytes)

      nada_recebido_volta
      expect(response.body).to include("não pode ser maior do que 1MB")
      expect(response.body.scan(aviso).size).to eq(1)
      expect(anexo_do_ranking.file.identifier).to eq(gravado)
    end

    # Controle: dentro do limite o arquivo do ranking e gravado.
    it "arquivo dentro do limite e gravado" do
      gravado = anexo_do_ranking.file.identifier

      enviar_ranking(200.kilobytes)

      expect(response).to have_http_status(:redirect)
      expect(anexo_do_ranking.file.identifier).not_to eq(gravado)
    end
  end
end
