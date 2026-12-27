# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "tmpdir"

# O cache dos uploaders na suite vai para uma pasta temporaria do processo,
# apagada na saida, e nao para o uploads/tmp do checkout, onde nada o apagaria.
# A copia de trabalho do cache! (CarrierWave.tmp_path) vai junto: no tmp/ do
# checkout, os workers do parallel_rspec veriam a pasta do envio uns dos outros.
# O spec/mutant/hooks.rb troca a pasta de novo, uma por mutante.
#
# O nome nao vem do Dir.mktmpdir: o dele (data-pid-sufixo) pode casar com o
# formato do id de cache, que o CarrierWave procura no caminho inteiro.
module UploadRoot
  UPLOADERS = Dir[Rails.root.join("app/uploaders/*.rb")].map do |arquivo|
    File.basename(arquivo, ".rb").camelize.constantize
  end.freeze

  def self.atual = @atual

  def self.usar(pasta)
    @atual = pasta.to_s
    UPLOADERS.each { |uploader| uploader.root = @atual }
    CarrierWave.tmp_path = File.join(@atual, "tmp")
  end
end

UploadRoot.usar(File.join(Dir.tmpdir, "sapos_suite_#{SecureRandom.alphanumeric(12)}"))

# So o processo que criou a pasta a apaga: o at_exit e herdado por fork.
dono = Process.pid
pasta_da_suite = UploadRoot.atual
at_exit { FileUtils.rm_rf(pasta_da_suite) if Process.pid == dono }
