# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Os PDFs do edital saem em tabelas com inline_format, que o próprio código usa
# para o negrito e para o link do arquivo enviado. O que o candidato, o
# recomendador e o avaliador digitaram é texto: sai como foi digitado, sem
# derrubar o PDF, sem mudar a aparência e sem pôr link no documento.
RSpec.describe "PDFs do edital com marcação digitada nos campos", type: :request do
  before(:each) do
    sign_in create_confirmed_user(
      [FactoryBot.create(:role_administrador)], "adm_marcacao_pdf@ic.uff.br", "Adm"
    )
  end

  def create_process(name: "Processo", fields: { "campo" => Admissions::FormField::STRING }, **attrs)
    template = create_admission_template("Inscricao", fields)
    create_closed_admission_process(template, simple_url: "marcacao-pdf", name: name, **attrs)
  end

  # O texto desenhado, conferido antes o que não pode haver num PDF em que
  # ninguém enviou arquivo: link para fora ou para o disco de quem o abre.
  def printed_text(path)
    get path

    expect(response).to have_http_status(:ok)
    expect(response.body.b).not_to include("/URI")
    expect(response.body.b).not_to include("/Launch")
    pdf_representation(response.body)
  end

  def complete_text(process)
    printed_text(complete_pdf_admission_process_path(process, format: :pdf))
  end

  def short_text(process)
    printed_text(short_pdf_admission_process_path(process, format: :pdf))
  end

  it "controle: o texto comum sai como digitado nos dois PDFs" do
    process = create_process
    create_application(process, name: "Ana Comum", fields: { "campo" => "Texto comum" })

    expect(complete_text(process)).to include("Nome Completo: Ana Comum", "Texto comum")
    expect(short_text(process)).to include("Ana Comum")
  end

  {
    "fonte que não existe" => "ini<font name='x'>meio</font>fim",
    "tamanho de letra que não cabe na página" => "ini<font size='500'>meio</font>fim",
    "tamanho de letra que não é número" => "ini<font size='abc'>meio</font>fim",
    "cor" => "ini<color rgb='FFFFFF'>meio</color>fim",
    "cor que não existe" => "ini<color rgb='zz'>meio</color>fim",
    "link" => "ini<link href='http://x.y'>meio</link>fim",
    "link na forma do HTML" => "ini<a href='http://x.y'>meio</a>fim",
    "link para arquivo local" => "ini<link local='/x'>meio</link>fim",
    "negrito, itálico e sublinhado" => "<b>a</b><i>b</i><u>c</u>",
    "negrito fechado sem ter sido aberto" => "ini</b>fim",
    "marca não fechada" => "ini<i>meio",
    "quebra de linha do HTML" => "ini<br>fim",
    "menor solto" => "nota 5 < 7 e > 3",
    "nome entre sinais de menor e maior" => "Fulano <fulano@x.y>",
    "e comercial" => "P&D",
    "entidades" => "ini &lt; &amp; &gt; fim",
  }.each do |label, typed|
    it "imprime como digitado: #{label}" do
      process = create_process
      create_application(process, name: typed, email: "ana@example.com", fields: { "campo" => typed })

      complete = complete_text(process)
      expect(complete).to include("Nome Completo: #{typed}")
      expect(complete).to match(/^ *campo #{Regexp.escape(typed)}$/)
      expect(short_text(process)).to include(typed)
    end
  end

  it "o candidato que digita marcação não altera a linha dos outros" do
    process = create_process
    create_application(process, name: "Ana <color rgb='FFFFFF'>", fields: { "campo" => "x" })
    create_application(process, name: "Bia", fields: { "campo" => "<font name='x'>" })
    create_application(process, name: "Caio", fields: { "campo" => "Texto comum" })

    expect(complete_text(process)).to include("Ana <color rgb='FFFFFF'>", "<font name='x'>", "Nome Completo: Caio", "Texto comum")
  end

  # O que chega por outro caminho que não o campo de texto: lista, cidade,
  # endereço, formação, pedido de carta, resposta do recomendador, parecer do
  # avaliador e os nomes que a gestão cadastra. <u> não derruba o PDF: some, e
  # o exemplo acusa cada valor que perdeu a marca.
  it "imprime como digitado o texto de todas as seções" do
    letter_template = create_admission_template(
      "Carta", { "resposta<u>" => Admissions::FormField::TEXT },
      template_type: Admissions::FormTemplate::RECOMMENDATION_LETTER
    )
    process = create_process(
      name: "Edital<u>", letter_template: letter_template, min_letters: 0, max_letters: 1,
      fields: {
        "rotulo<u>" => Admissions::FormField::STRING,
        "cidade" => Admissions::FormField::CITY,
        "endereco" => Admissions::FormField::RESIDENCY,
        "formacao" => {
          field_type: Admissions::FormField::SCHOLARITY,
          configuration: { "values" => ["Nivel<u>"], "statuses" => ["Completo"] },
        },
      }
    )
    phase = add_phase(
      process, 1, name: "Fase<u>",
      member_form: create_admission_template("Parecer", { "parecer" => Admissions::FormField::STRING })
    )
    reviewer = professor_user("avaliador@example.com")
    reviewer.update_columns(name: "Avaliador<u>")
    ana = create_application(
      process, name: "Ana<u>", email: "ana@example.com",
      fields: { "rotulo<u>" => "Valor<u>", "cidade" => "Cidade<u> <$> RJ <$> Brasil", "endereco" => "Rua<u> <$> 10" }
    )
    scholarity_field = process.form_template.fields.find_by!(name: "formacao")
    FactoryBot.create(:filled_form_field, filled_form: ana.filled_form, form_field: scholarity_field, value: nil)
      .scholarities.create!(level: "Nivel<u>", status: "Completo", institution: "Escola<u>", course: "Curso<u>")
    letter = ana.letter_requests.create!(name: "Rec<u>", email: "rec@example.com", telephone: "21<u>")
    letter.filled_form.update!(is_filled: true)
    fill_fields(letter.filled_form, { "resposta<u>" => "Recomendo<u>" })
    create_evaluation(ana, phase, reviewer, fields: { "parecer" => "Aprovar<u>" })
    FactoryBot.create(
      :admission_pendency, admission_application: ana, admission_phase: phase,
      mode: Admissions::AdmissionPendency::MEMBER, user: reviewer, status: Admissions::AdmissionPendency::OK
    )

    typed = %w[
      Edital<u> Ana<u> rotulo<u> Valor<u> Cidade<u> Rua<u> Nivel<u> Escola<u>
      Curso<u> Rec<u> 21<u> resposta<u> Recomendo<u> Fase<u> Avaliador<u> Aprovar<u>
    ]
    text = complete_text(process)
    expect(typed.reject { |value| text.include?(value) }).to eq([])

    text = short_text(process)
    expect(%w[Edital<u> Ana<u>].reject { |value| text.include?(value) }).to eq([])
  end

  # Na configuração padrão, a lista do PDF completo e o cabeçalho do curto só
  # têm coluna do sistema. O relatório configurado põe ali o nome do campo.
  it "imprime como digitado o nome do campo no relatório configurado" do
    process = create_process(fields: { "rotulo<u>" => Admissions::FormField::STRING })
    create_application(process, name: "Ana", fields: { "rotulo<u>" => "Valor<u>" })
    post custom_report_generate_admission_processes_path, params: {
      record: {
        name: "Relatorio", group_column_tabular: Admissions::AdmissionReportConfig::MERGE,
        groups: {
          "g1" => {
            order: "1", mode: Admissions::AdmissionReportGroup::FIELD, in_simple: "1",
            operation: Admissions::AdmissionReportGroup::INCLUDE,
            pdf_format: Admissions::AdmissionReportGroup::LIST,
            columns: { "c1" => { name: "rotulo<u>", order: "1" } },
          },
        },
      },
    }
    expect(flash[:info]).to eq("Relatório configurado")

    expect(complete_text(process)).to include("rotulo<u>: Valor<u>")
    expect(short_text(process)).to include("rotulo<u>", "Valor<u>")
  end

  # Quando falta o formulário da fase, a coluna sai com "<não encontrado>", que
  # é texto do sistema e perdia o sinal de menor.
  it "imprime inteiro o aviso de campo não encontrado" do
    process = create_process
    create_application(process, name: "Ana")

    expect(complete_text(process)).to include("<não encontrado>")
  end

  describe "arquivo enviado" do
    def attach(filename)
      upload = Rack::Test::UploadedFile.new(Rails.root.join("spec/fixtures/user.png"), "image/png")
      # O uploader põe o nome em minúsculas no próprio objeto.
      allow(upload).to receive(:original_filename).and_return(filename.dup)
      process = create_process(fields: { "anexo" => Admissions::FormField::FILE })
      create_application(process, name: "Ana", fields: { "anexo" => { file: upload } })
      process
    end

    # O link é do código, não do candidato: continua clicável.
    def expect_file_link(process, filename)
      get complete_pdf_admission_process_path(process, format: :pdf)

      expect(response).to have_http_status(:ok)
      links = response.body.b.scan(%r{/URI \((.*?)\)}).flatten.uniq
      hash = Admissions::FilledFormField.last.file.medium_hash
      expect(links).to eq([download_url(hash)])
      expect(pdf_representation(response.body)).to include(filename)
    end

    it "controle: mantém o link para o arquivo" do
      expect_file_link(attach("anexo.png"), "anexo.png")
    end

    # O CarrierWave já troca por "_" o que não é letra, dígito, ponto ou hífen.
    it "controle: o nome do arquivo com marcação chega limpo ao PDF" do
      expect_file_link(attach("a<font name='x'>b.png"), "a_font_name__x__b.png")
    end
  end
end
