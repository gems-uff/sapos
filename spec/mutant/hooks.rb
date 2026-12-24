# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Um banco por worker do mutant, como o por_worker.sh da skill suite-mariadb faz
# para o parallel_rspec: o worker 0 fica com sapos_test, o 1 com sapos_test2, e
# assim por diante. Sem isto os workers dividem o banco, e o
# DatabaseCleaner.clean_with(:truncation) do before(:suite) de um apaga o dado
# do exemplo que o outro esta rodando.
#
# A URL reescrita vai tambem para o ENV, e as configuracoes sao relidas: o
# cliente proprio do Query.run_read_only_query monta a conexao a partir delas,
# e a rake task de notificacoes, outro processo, herda o ENV.
#
# Fora do MariaDB (sem DATABASE_URL com /sapos_test?) nada muda, e a rodada
# precisa de --jobs 1: os workers dividiriam o mesmo arquivo SQLite.
banco_do_worker = lambda do |index:|
  url = ENV["DATABASE_URL"].to_s
  next unless url.include?("/sapos_test?")

  numero = index.zero? ? "" : (index + 1).to_s
  ENV["TEST_ENV_NUMBER"] = numero
  ENV["DATABASE_URL"] = url.sub("/sapos_test?", "/sapos_test#{numero}?")
  ActiveRecord::Base.configurations = Rails.application.config.database_configuration
  ActiveRecord::Base.establish_connection(:test)
end

hooks.register(:mutation_worker_process_start, &banco_do_worker)
hooks.register(:test_worker_process_start, &banco_do_worker)

# Uma pasta por mutante, com o nome do processo, sob uma raiz so: o Tempfile, o
# mktmpdir e o cache dos uploaders de um mutante nao encontram os de outro.
#
# O gancho roda no processo do mutante, e o mutant nao oferece gancho no pai
# para quando ele termina: o morto por tempo nao limpa nada. Quem apaga e o
# mutante seguinte, que remove as pastas de processo que ja nao existe. As dos
# ultimos ficam ate o fim da rodada; o lote.sh da skill teste-de-mutacao apaga a
# raiz.
#
# A pasta corrente continua sendo a raiz do checkout, como em producao: trocada,
# ela mataria o mutante que tira o Rails.root de um caminho, equivalente la.
raiz_dos_mutantes = ENV["MUTANT_RAIZ"] || File.join(Dir.tmpdir, "sapos_mutant_#{Process.uid}")

processo_vivo = lambda do |pid|
  Process.kill(0, pid)
  true
rescue Errno::ESRCH
  false
rescue Errno::EPERM
  true
end

hooks.register(:mutation_insert_pre) do |mutation:|
  pasta = File.join(raiz_dos_mutantes, Process.pid.to_s)
  FileUtils.mkdir_p(raiz_dos_mutantes)
  Dir.each_child(raiz_dos_mutantes) do |nome|
    outra = File.join(raiz_dos_mutantes, nome)
    FileUtils.rm_rf(outra) if outra == pasta || !processo_vivo.call(nome.to_i)
  end
  FileUtils.mkdir_p(pasta)
  ENV["TMPDIR"] = pasta
  UploadRoot.usar(File.join(pasta, "envios"))
end
