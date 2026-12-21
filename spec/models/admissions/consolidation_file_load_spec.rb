# frozen_string_literal: true

require "rails_helper"

RSpec.describe Admissions::AdmissionApplication, "arquivos na consolidação", type: :model do
  before(:each) do
    template = create_admission_template("Inscrição", {
      "nota" => Admissions::FormField::NUMBER,
      "anexo" => Admissions::FormField::FILE
    })
    @process = create_closed_admission_process(template, simple_url: "consolidacao-arquivo")
    @phase = add_phase(
      @process, 1, name: "Análise",
      consolidation_form: create_consolidation_template("Consolidação", { "um" => code_field("1") }),
      approval_condition: field_condition("nota", Admissions::FormCondition::GE, "7")
    )
  end

  let(:fixture) { Rails.root.join("spec/fixtures/user.png") }

  # O find descarta o uploader que o envio deixou em memória
  def candidatura(anexo)
    criada = create_application(
      @process, fields: { "nota" => "8", "anexo" => anexo }, admission_phase: @phase
    )
    described_class.find(criada.id)
  end

  def campo_anexo(application)
    application.filled_form.fields.find { |f| f.form_field.name == "anexo" }
  end

  def com_arquivo
    candidatura({ file: Rack::Test::UploadedFile.new(fixture, "image/png") })
  end

  it "não traz o conteúdo do arquivo para a memória" do
    application = com_arquivo

    application.consolidate_phase(@phase)

    linha = campo_anexo(application).file.file.file
    expect(linha.has_attribute?(:binary)).to be(false)
  end

  it "continua entregando o conteúdo a quem lê o arquivo" do
    application = com_arquivo

    application.consolidate_phase(@phase)

    expect(campo_anexo(application).file.read.b).to eq(File.binread(fixture))
  end

  it "controle: sem arquivo, não consulta carrier_wave_files" do
    application = candidatura({})
    consultas = []
    contar = ->(*, payload) { consultas << 1 if payload[:sql].include?("carrier_wave_files") }

    ActiveSupport::Notifications.subscribed(contar, "sql.active_record") do
      application.consolidate_phase(@phase)
    end

    expect(consultas).to be_empty
  end
end
