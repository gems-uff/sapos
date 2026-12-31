# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A gravação recusada por validação devolve o formulário com o que a pessoa
# preencheu, menos a marca de "Remover arquivo": FilledForm#discard_unsaved_uploads
# recarrega do banco o campo de arquivo alterado, e a marca vai junto. Corrigido
# o campo que reprovou, o envio seguinte grava e o arquivo continua lá.
#
# A recusa aqui vem do campo obrigatório só com espaço: o navegador o aceita, e
# o servidor não.
RSpec.describe "Remoção de arquivo no envio recusado por validação", type: :request do
  before(:each) do
    allow(Notifier).to receive(:send_emails).and_return([])

    inscricao = create_admission_template("Inscricao", {
      "Dado" => { field_type: Admissions::FormField::STRING, configuration: { "required" => true } },
      "Anexo" => Admissions::FormField::FILE,
    })
    @processo = create_closed_admission_process(
      inscricao, simple_url: "remover-anexo", edit_date: Date.current + 5.days
    )
    anexo = Rack::Test::UploadedFile.new(Rails.root.join("spec", "fixtures", "user.png"))
    @inscricao = create_application(@processo, fields: { "Dado" => "x", "Anexo" => { file: anexo } })
  end

  def paginas(quem)
    if quem == :candidato
      enter_application(@inscricao)
      onde = { admission_id: @processo.simple_id, id: @inscricao.token }
      return [edit_admission_apply_path(**onde), admission_apply_path(**onde)]
    end
    membro = professor_user("membro-remover@ic.uff.br")
    ficha = create_admission_template("Ficha", { "Resumo" => Admissions::FormField::STRING })
    fase = add_phase(@processo, 1, can_edit_candidate: true, shared_form: ficha)
    add_committee(fase, [membro])
    @inscricao.update!(admission_phase: fase)
    fase.create_pendencies_for_candidate(@inscricao)
    sign_in membro
    [edit_admission_application_path(@inscricao), admission_application_path(@inscricao)]
  end

  def anexo_gravado?
    @inscricao.filled_form.fields.reload.find { |campo| campo.form_field.name == "Anexo" }.file.present?
  end

  # O envio da página, com `dado` digitado e, se pedido, o arquivo marcado como
  # o link "Remover arquivo" marca.
  def digitar(record, dado, remover: false)
    record["filled_form_attributes"]["fields_attributes"].each_value do |campo|
      nome = Admissions::FormField.find(campo["form_field_id"]).name
      campo["value"] = dado if nome == "Dado"
      campo["remove_file"] = "true" if nome == "Anexo" && remover
    end
    record
  end

  { candidato: "na página do candidato", equipe: "na edição pela comissão" }.each do |quem, onde|
    describe onde do
      before(:each) do
        @edicao, @gravacao = paginas(quem)
        get @edicao
        expect(response).to have_http_status(:ok)
        @record = envio_de(Nokogiri::HTML(response.body))
      end

      def recusado(record)
        put @gravacao, params: { record: record }
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("não pode ficar em branco")
        expect(anexo_gravado?).to be(true)
      end

      # Controle: sem a recusa no meio, a remoção vale.
      it "remove o arquivo quando o envio é aceito" do
        put @gravacao, params: { record: digitar(@record, "novo", remover: true) }

        expect(response).to have_http_status(:redirect)
        expect(anexo_gravado?).to be(false)
      end

      # Controle: a página que volta não marca a remoção que ninguém pediu.
      it "não marca a remoção que não foi pedida" do
        recusado(digitar(@record, " "))

        expect(marcas_de_remocao).to eq(["false"])
      end

      it "volta com a remoção marcada", pending: "issue #838" do
        recusado(digitar(@record, " ", remover: true))

        expect(marcas_de_remocao).to eq(["true"])
      end

      it "remove o arquivo no envio corrigido", pending: "issue #838" do
        recusado(digitar(@record, " ", remover: true))

        put @gravacao, params: { record: digitar(envio_de(pagina_devolvida), "novo") }

        expect(response).to have_http_status(:redirect)
        expect(anexo_gravado?).to be(false)
      end
    end
  end
end
