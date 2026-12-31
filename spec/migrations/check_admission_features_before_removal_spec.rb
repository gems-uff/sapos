# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"
require Rails.root.join("db/migrate/20261230205900_check_admission_features_before_removal.rb")

# Antes da primeira das seis remoções da #855, a conferência diz de uma vez tudo
# o que está em uso, e não deixa nenhuma começar. O que conta como uso de cada
# recurso está nos specs das remoções, que usam as mesmas conferências.
RSpec.describe CheckAdmissionFeaturesBeforeRemoval do
  # recurso => o que o põe em uso na linha de id dado, e o que a mensagem diz
  usos = {
    keep_in_phase_condition: [
      ->(spec, id) { spec.scratch_insert(:admission_phases, id: id, keep_in_phase_condition_id: 1) },
      /Condição de não-reprovação.*: 1 \(id 7\); em edital em andamento: 0\./m
    ],
    candidate_can_see_flags: [
      ->(spec, id) { spec.scratch_insert(:ranking_configs, id: id, candidate_can_see: true) },
      /Marcas que mostram.*posição": 1 \(id 7\); em edital em andamento: 0\./m
    ],
    candidate_form: [
      ->(spec, id) { spec.scratch_insert(:admission_phases, id: id, candidate_form_id: 1) },
      /Segundo formulário.*escolhido: 1 \(id 7\); em edital em andamento: 0\./m
    ],
    require_session: [
      ->(spec, id) { spec.scratch_insert(:admission_processes, id: id, require_session: false) },
      /sem o código.*desmarcado: 1 \(id 7\); abertos hoje: 0\./m
    ],
    sql_options: [
      ->(spec, id) { spec.campo(id, "values_use_sql" => true) }, /consulta SQL.*\(form_fields\): 1 \(id 7\)\./m
    ],
    default_and_placeholder: [
      ->(spec, id) { spec.campo(id, "default" => "A") }, /Valor padrão.*\(form_fields\): 1 \(id 7\)\./m
    ],
  }

  before(:each) do
    flags = described_class::FLAGS
    scratch_admission_processes { |t| t.boolean :require_session, default: true, null: false }
    scratch_connection.create_table(:form_conditions) { |t| t.string :mode }
    scratch_connection.create_table(:form_templates) { |t| t.string :name }
    scratch_connection.create_table(:admission_phases) do |t|
      t.string :name
      t.integer :keep_in_phase_condition_id
      t.integer :candidate_form_id
      flags[:admission_phases].each { |flag| t.boolean flag, default: false, null: false }
    end
    scratch_connection.create_table(:ranking_configs) do |t|
      t.string :name
      flags[:ranking_configs].each { |flag| t.boolean flag, default: false, null: false }
    end
    scratch_connection.create_table(:admission_phase_results) do |t|
      t.string :mode
      t.integer :filled_form_id, :admission_application_id, :admission_phase_id
    end
    scratch_connection.create_table(:filled_form_fields) do |t|
      t.integer :filled_form_id, :form_field_id
      t.string :value, :list, :file
    end
    scratch_connection.create_table(:filled_form_field_scholarities) do |t|
      t.integer :filled_form_field_id
      t.string :level, :institution, :course
    end
    scratch_connection.create_table(:form_fields) do |t|
      t.string :name, :field_type
      t.text :configuration
    end

    # Cada tabela com uma linha que não usa nada.
    scratch_insert(:form_conditions, id: 1, mode: "Condição")
    scratch_insert(:form_templates, id: 1, name: "Complemento")
    %i[admission_phases ranking_configs admission_processes].each { |table| scratch_insert(table, id: 1) }
    scratch_insert(:form_fields, id: 1, name: "Regime", field_type: Admissions::FormField::STRING, configuration: "{}")
  end

  def campo(id, configuracao)
    scratch_insert(:form_fields, id: id, field_type: Admissions::FormField::SELECT, configuration: JSON.dump(configuracao))
  end

  # O formulário de uma fase, com um campo respondido e uma formação, de mesmo id.
  def formulario(id, modo, enviado: false, fase: 1)
    scratch_insert(:admission_applications, id: id, name: "Candidatura #{id}")
    scratch_insert(:filled_forms, id: id, is_filled: enviado)
    scratch_insert(:filled_form_fields, id: id, filled_form_id: id, form_field_id: 1, value: "Integral")
    scratch_insert(:filled_form_field_scholarities, id: id, filled_form_field_id: id, level: "Graduação")
    scratch_insert(:admission_phase_results, id: id, mode: modo, filled_form_id: id, admission_application_id: id, admission_phase_id: fase)
  end

  # Todas as linhas do banco, por tabela e id.
  def banco
    scratch_connection.tables.sort.index_with do |table|
      scratch_connection.select_all("SELECT * FROM #{table}").to_a.index_by { |row| row["id"] }
    end
  end

  # As linhas que mudaram entre duas leituras do banco: { tabela => ids }.
  def mudadas(antes, depois)
    antes.to_h { |table, rows| [table, (rows.keys | depois[table].keys).reject { |id| rows[id] == depois[table][id] }] }.compact_blank
  end

  def mensagem
    run_migration(described_class, :up)
    nil
  rescue RuntimeError => erro
    erro.message
  end

  # Os comandos que a mensagem dá, como a pessoa os copiaria.
  def comandos(texto)
    texto.scan(/^ +((?:SELECT|UPDATE|DELETE)\b.*?;)$/m).flatten
  end

  it "não faz nada, nem na volta, quando nenhum recurso está em uso" do
    expect { expect(mensagem).to be_nil }.not_to change { banco }
    expect { run_migration(described_class, :down) }.not_to change { banco }
  end

  # Remoção que use o módulo e não esteja na conferência só barraria no meio.
  it "confere todos os recursos que as migrations removem" do
    remocoes = Rails.root.glob("db/migrate/*.rb").sort.map(&:read)
      .select { |codigo| codigo.include?("include AdmissionRemovalChecks") && codigo.exclude?("abort_if_any_in_use") }

    expect(remocoes.map { |codigo| codigo[/abort_if_in_use\(:(\w+)\)/, 1] }).to eq(described_class::FEATURES.map(&:to_s))
    expect(usos.keys).to eq(described_class::FEATURES)
  end

  usos.each do |recurso, (usar, dito)|
    it "para e diz só o que está em uso: #{recurso}" do
      usar.call(self, 7)

      expect { expect(mensagem).to match(dito).and include("(1). Nenhum deles foi removido ainda", "issues/855") }
        .not_to change { banco }
      expect(mensagem.scan(/^\d\. /)).to eq(["1. "])
      expect(mensagem).not_to include("db:rollback")
    end
  end

  it "lista todos de uma vez quando há mais de um em uso" do
    usos.values_at(:keep_in_phase_condition, :require_session).each { |usar, _| usar.call(self, 7) }

    expect(mensagem).to match(/\(2\)\. Nenhum deles.*^1\. "Condição de não-reprovação".*^2\. Inscrição sem o código/m)
  end

  # O banco em que as remoções já rodaram, antes de a conferência existir.
  it "pula o recurso cuja coluna já não existe, e confere os outros" do
    campo(7, "default" => "A")
    formulario(3, "Candidato", enviado: true)
    scratch_connection.remove_columns(:admission_phases, :keep_in_phase_condition_id, :candidate_form_id, *described_class::FLAGS[:admission_phases])
    scratch_connection.remove_columns(:ranking_configs, *described_class::FLAGS[:ranking_configs])
    scratch_connection.remove_columns(:admission_processes, :require_session)

    expect(mensagem).to match(/\(1\)\..*^1\. "Valor padrão"/m)
    expect(mensagem.scan(/^\d\. /)).to eq(["1. "])
  end

  describe "o que está em uso agora" do
    def edital(id, inicio, fim, edicao = nil, **mais)
      scratch_insert(:admission_processes, id: id, start_date: Date.current + inicio, end_date: Date.current + fim,
        edit_date: edicao && Date.current + edicao, **mais)
    end

    # O edital em uma fase e um ranking só dele, de mesmo id, com as marcas ligadas.
    def com_marcas(id)
      scratch_insert(:admission_phases, id: id, candidate_can_see_member: true)
      scratch_insert(:ranking_configs, id: id, candidate_can_see: true)
      scratch_insert(:admission_process_phases, admission_process_id: id, admission_phase_id: id)
      scratch_insert(:admission_process_rankings, admission_process_id: id, ranking_config_id: id)
    end

    def candidatura(id, edital, situacao, enviada: true)
      scratch_insert(:filled_forms, id: id, is_filled: enviada)
      scratch_insert(:admission_applications, id: id, admission_process_id: edital, status: situacao, filled_form_id: id)
    end

    it "na inscrição sem código, conta o edital no prazo de inscrição ou de edição, hoje inclusive" do
      edital(10, -5, 0, require_session: false)
      edital(11, 0, 0, 0, require_session: false)
      edital(12, -9, -5, 0, require_session: false)
      edital(13, -9, -1, -1, require_session: false)
      edital(14, 1, 5, 5, require_session: false)

      expect(mensagem).to include("desmarcado: 5 (id 10, 11, 12, 13, 14); abertos hoje: 3 (id 10, 11, 12).")
    end

    # A regra, o formulário e as marcas da fase valem sobretudo depois do prazo.
    it "nas fases e nos rankings, conta também o edital encerrado com candidatura enviada sem decisão" do
      edital(10, -1, 1)
      (11..16).each { |id| edital(id, -9, -5) }
      (10..16).each { |id| com_marcas(id) }
      candidatura(1, 11, nil)
      candidatura(2, 12, Admissions::AdmissionApplication::ERROR)
      Admissions::AdmissionApplication::END_OF_PHASE_STATUSES.each_with_index { |situacao, i| candidatura(3 + i, 13 + i, situacao) }
      candidatura(9, 16, nil, enviada: false)

      expect(mensagem.scan("7 (id 10, 11, 12, 13, 14, 15, 16); em edital em andamento: 3 (id 10, 11, 12).").size).to eq(2)
      expect(mensagem).to include("ainda sem decisão")
    end

    it "diz uma vez a fase que está em dois editais" do
      [10, 11].each { |id| edital(id, -1, 1) }
      com_marcas(10)
      scratch_insert(:admission_process_phases, admission_process_id: 11, admission_phase_id: 10)

      expect(mensagem).to include("1 (id 10); em edital em andamento: 1 (id 10).")
    end
  end

  describe "os comandos da mensagem" do
    {
      keep_in_phase_condition: ["admission_phases", "keep_in_phase_condition_id" => 1],
      candidate_can_see_flags: ["ranking_configs", "candidate_can_see" => 1],
      candidate_form: ["admission_phases", "candidate_form_id" => 1],
      require_session: ["admission_processes", "require_session" => 0],
    }.each do |recurso, (tabela, valor)|
      it "mostram o valor atual e desligam só as linhas listadas: #{recurso}" do
        usar = usos.fetch(recurso).first
        [7, 8].each { |id| usar.call(self, id) }
        mostrar, desligar, *outros = comandos(mensagem)
        expect(outros).to be_empty
        # Em uso depois da mensagem: não está nela, e nenhum comando a alcança.
        usar.call(self, 9)
        antes = banco

        expect(scratch_connection.select_all(mostrar).to_a).to match([7, 8].map { |id| hash_including("id" => id, **valor) })
        scratch_connection.execute(desligar)

        expect(mudadas(antes, banco)).to eq(tabela => [7, 8])
        expect(mensagem).to match(/: 1 \(id 9\);/)
        comandos(mensagem).each { |comando| scratch_connection.execute(comando) }
        expect(mensagem).to be_nil
      end
    end

    it "guardam as respostas não enviadas antes de apagá-las, e só depois tiram o formulário da fase" do
      scratch_insert(:admission_phases, id: 7, name: "Etapa", candidate_form_id: 1)
      formulario(3, "Candidato")
      formulario(4, "Compartilhado")
      formulario(5, "Candidato")
      mostrar, *mudar = comandos(mensagem)
      formulario(6, "Candidato")
      antes = banco

      expect(scratch_connection.select_all(mostrar).to_a).to match([3, 5].map { |id|
        hash_including("id" => id, "candidatura" => id, "name" => "Candidatura #{id}", "campo" => "Regime", "value" => "Integral", "level" => "Graduação")
      })
      expect(mudar.map { |comando| comando[/\A\w+ (FROM )?\w+/] }).to eq(
        ["DELETE FROM filled_form_field_scholarities", "UPDATE filled_form_fields", "SELECT id", "UPDATE admission_phases"]
      )
      mudar.each { |comando| scratch_connection.execute(comando) }

      expect(mudadas(antes, banco)).to eq(
        "admission_phases" => [7], "filled_form_field_scholarities" => [3, 5], "filled_form_fields" => [3, 5]
      )
      expect(mensagem).to include("gravado: 1 (id 6).")
      comandos(mensagem).each { |comando| scratch_connection.execute(comando) }
      expect(mensagem).to be_nil
    end

    # A versão anterior continua no ar enquanto a pessoa lê a mensagem.
    describe "quando o candidato envia o formulário depois da mensagem" do
      before(:each) do
        scratch_insert(:admission_phases, id: 7, name: "Etapa", candidate_form_id: 1)
        [3, 5].each { |id| formulario(id, "Candidato", fase: 7) }
        @mostrar, *@mudar = comandos(mensagem)
        scratch_connection.execute("UPDATE filled_forms SET is_filled = 1 WHERE id = 3")
      end

      it "apagam só a resposta que continua não enviada" do
        antes = banco

        @mudar.each { |comando| scratch_connection.execute(comando) }

        expect(mudadas(antes, banco).slice("filled_form_fields", "filled_form_field_scholarities")).to eq(
          "filled_form_fields" => [5], "filled_form_field_scholarities" => [5]
        )
      end

      it "mostram qual foi enviada" do
        expect(scratch_connection.select_all(@mostrar).to_a.to_h { |row| row.values_at("id", "enviado") }).to eq(3 => 1, 5 => 0)
      end

      it "deixam o formulário na fase da resposta enviada, para o relatório a trazer" do
        @mudar.each { |comando| scratch_connection.execute(comando) }

        expect(scratch_connection.select_value("SELECT candidate_form_id FROM admission_phases WHERE id = 7")).to eq(1)
        expect(mensagem).to match(/enviou.*: 1 \(id 3\)\..*gravado: 0\./m)
      end
    end

    it "mandam guardar a resposta enviada pelo relatório, antes de tirar o formulário da fase, e não mexem nela" do
      scratch_insert(:admission_phases, id: 7, candidate_form_id: 1)
      formulario(3, "Candidato", enviado: true, fase: 7)

      expect(mensagem).to match(/enviou.*: 1 \(id 3\)\..*Guarde as respostas enviadas.*escreva na issue.*UPDATE admission_phases/m)
      expect(mensagem).not_to include("não saem em relatório")
      expect { comandos(mensagem).each { |comando| scratch_connection.execute(comando) } }.not_to change { banco }
    end
  end

  # A opção em branco do campo Seleção vem sempre (#855): a que abria em branco
  # pela marca, sem texto, não muda, e a mensagem não a cita. Para a que abria
  # respondida, a mensagem manda apagar o texto e deixar a marca: na versão
  # anterior, sem a marca, a lista abre na primeira opção.
  it "não acusa a seleção que abria em branco, e segue acusando a que abria respondida" do
    campo(7, "default_check" => true, "default" => "", "values" => ["A"])
    expect(mensagem).to be_nil

    campo(8, "default_check" => true, "default" => "A", "values" => ["A"])
    expect(mensagem).to include("(form_fields): 1 (id 8).")
    expect(mensagem).to include("Na Seleção, não desligue a marca")
    expect(mensagem).not_to match(/passa a abrir|Não informado/)
  end
end
