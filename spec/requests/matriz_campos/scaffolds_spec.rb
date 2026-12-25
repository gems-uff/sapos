# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A matriz de campos (spec/support/field_matrix.rb) roda por grupo de perfis,
# um arquivo cada, com um scaffold por linha. Aqui se cobra que nada fique de
# fora: todo scaffold com modelo está incluído nos três arquivos ou listado
# como sem registro, o listado continua sem registro, e o baseline não tem
# bloco sem dono. O bloco que falta no baseline é o próprio exemplo que acusa.
RSpec.describe "Matriz de campos: scaffolds", type: :request do
  include AbilityDataset
  include RouteProbe
  include FieldMatrix

  let(:controllers) { scaffolds_com_modelo.map { |scaffold| scaffold[:controller] } }
  let(:medidos) { controllers - FieldMatrix::SEM_REGISTRO }

  it "tem um arquivo por grupo de perfis" do
    existentes = Dir.glob("*_spec.rb", base: __dir__) - [File.basename(__FILE__)]
    expect(existentes).to match_array(FieldMatrix::GRUPOS.keys.map { |grupo| "#{grupo}_spec.rb" })
  end

  it "põe cada perfil com login em um grupo" do
    com_login = AbilityDataset::PERFIS.map(&:first) - ["visitante"]
    expect(FieldMatrix::GRUPOS.values.flatten).to match_array(com_login)
  end

  it "não lista como sem registro o que não é scaffold com modelo" do
    expect(FieldMatrix::SEM_REGISTRO - controllers).to be_empty
  end

  INCLUSAO_DE_CAMPOS = /^\s*it_behaves_like "matriz de campos", "([^"]+)", "([^"]+)"\s*$/

  FieldMatrix::GRUPOS.each do |grupo, rotulos|
    describe grupo do
      it "inclui cada scaffold medido uma vez" do
        inclusoes = File.read(File.join(__dir__, "#{grupo}_spec.rb")).scan(INCLUSAO_DE_CAMPOS)

        expect(inclusoes.map(&:first).uniq).to eq([grupo])
        expect(inclusoes.map(&:last)).to match_array(medidos),
          "o scaffold novo entra nos três arquivos ou, se o conjunto de dados não tem registro dele, " \
          "em FieldMatrix::SEM_REGISTRO.\nfaltam: #{medidos - inclusoes.map(&:last)}\n" \
          "sobram: #{inclusoes.map(&:last) - medidos}\n" \
          "repetidos: #{inclusoes.map(&:last).tally.select { |_, vezes| vezes > 1 }.keys}"
      end

      it "não tem no baseline bloco sem dono nem fora de ordem" do
        baseline = GoldenMaster::GOLDEN_DIR.join("matriz_campos_#{grupo}.txt").read
        chaves = baseline.split(/^(?=== )/).map { |bloco| bloco[/\A== (.*?) \| /, 1] }

        expect(chaves.uniq - medidos).to be_empty
        expect(chaves).to eq(chaves.sort_by { |chave| medidos.index(chave) })
      end

      it "não tem registro para medir nos scaffolds listados como sem registro" do
        travel_to GoldenMaster::FROZEN_AT do
          build_ability_dataset
          listados = scaffolds_com_modelo.select { |s| FieldMatrix::SEM_REGISTRO.include?(s[:controller]) }
          com_registro = rotulos.flat_map do |rotulo|
            vestir_perfil(perfil(rotulo))
            listados.filter_map { |s| s[:controller] if alvos_de_campo(s, rotulo).any? }
          end

          expect(com_registro.uniq).to be_empty,
            "agora têm registro: inclua-os nos três arquivos e tire-os de FieldMatrix::SEM_REGISTRO"
        end
      end
    end
  end
end
