# frozen_string_literal: true

# Junta a cobertura das máquinas que dividem a suíte no CI e escreve o
# coverage/coverage.xml (Cobertura) que os uploads publicam e, quando a suíte
# rodou com COVERAGE_TRACK_TESTS, o coverage/coverage.json com o mapa por
# exemplo (seção `contexts`) que o mutant lê.
#
# uso: bundle exec ruby .github/scripts/collate-coverage.rb RESULTSET...
#
# Cada máquina roda parte dos arquivos sob o parallel_rspec, e o
# coverage/.resultset.json dela guarda uma entrada por worker; o coverage.xml
# que ela escreve cobre só a parte dela. O collate soma as entradas de todas.
# O perfil é o "rails" do spec/rails_helper.rb: o resultset guarda a cobertura
# crua, e os filtros entram aqui, na formatação.
require "simplecov"
require "simplecov-cobertura"

abort "uso: collate-coverage.rb RESULTSET..." if ARGV.empty?
# O simplecov le resultset ausente ou vazio como {}, e a cobertura sairia so
# das outras maquinas, sem erro. Vale tambem para o arquivo que contem {}.
require "json"
vazios = ARGV.reject do |caminho|
  File.size?(caminho) && JSON.parse(File.read(caminho)).values.any? do |entrada|
    entrada.is_a?(Hash) && !entrada["coverage"].to_h.empty?
  end
rescue JSON::ParserError
  false
end
abort "resultset ausente ou vazio: #{vazios.join(" ")}" if vazios.any?

SimpleCov.collate(ARGV, "rails") do
  formatter SimpleCov::Formatter::MultiFormatter.new([
    SimpleCov::Formatter::CoberturaFormatter,
    SimpleCov::Formatter::JSONFormatter,
  ])
end

# O simplecov só mantém o mapa quando todos os resultsets o têm. Sem ele, o
# coverage.json não serve ao mutant e não se publica.
mapa = File.join(SimpleCov.coverage_path, "coverage.json")
File.delete(mapa) unless JSON.parse(File.read(mapa)).key?("contexts")
