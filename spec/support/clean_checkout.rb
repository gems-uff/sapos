# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Acusa o que a suite criou no checkout e deixou la. Arquivo de spec vai para a
# pasta temporaria (Dir.tmpdir): no checkout ele acumula sem ninguem ver, porque
# tmp/ e uploads/ estao no .gitignore, e e dividido entre rodadas simultaneas.
#
# No CI a rodada falha. Fora dele so avisa: o servidor de desenvolvimento e o
# editor tambem criam arquivo no checkout durante a rodada.
module CleanCheckout
  PASTAS = [".", "tmp", "uploads", "uploads/tmp"].freeze
  # O que a propria rodada cria: cobertura, log, cache do sprockets, downloads
  # do navegador, trava do assets e segredo do primeiro boot.
  DA_RODADA = %r{\A(coverage|log|tmp|tmp/(cache|test_downloads\d*|capybara|screenshots|pids|sockets|
    asset_freshness\.lock|local_secret\.txt|parallel_runtime_rspec\.log))\z}x

  def self.entradas(raiz = Rails.root)
    PASTAS.flat_map do |pasta|
      caminho = File.join(raiz, pasta)
      next [] unless File.directory?(caminho)

      Dir.children(caminho).map { |nome| pasta == "." ? nome : "#{pasta}/#{nome}" }
    end
  end

  def self.novas(antes, raiz = Rails.root)
    (entradas(raiz) - antes).grep_v(DA_RODADA).sort
  end
end

# O mutant roda os ganchos de suite dentro de cada mutante: ali a conferencia
# acusaria o arquivo de outro worker, e a falha mataria o mutante a toa.
unless defined?(Mutant)
  RSpec.configure do |config|
    entradas = nil
    config.before(:suite) { entradas = CleanCheckout.entradas }
    config.after(:suite) do
      novas = CleanCheckout.novas(entradas)
      if novas.any?
        puts "Arquivo novo no checkout durante a rodada (use Dir.tmpdir nos specs):"
        puts "  #{novas.join("\n  ")}"
        raise "A suite deixou arquivo no checkout" if ENV["CI"]
      end
    end
  end
end
