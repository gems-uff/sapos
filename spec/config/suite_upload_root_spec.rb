# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Os uploaders guardam o cache em Rails.root/uploads/tmp, e nada na suite o
# apaga: cada rodada deixava mais de cem pastas no checkout, escondidas pelo
# .gitignore, e os mutantes de uma campanha dividiam a mesma pasta. O
# spec/support/upload_root.rb leva o cache da suite para uma pasta temporaria.
RSpec.describe "Pasta dos uploaders na suite" do
  uploaders = Dir[Rails.root.join("app/uploaders/*.rb")].map { |arquivo| File.basename(arquivo, ".rb").camelize }

  it "encontra os uploaders do sistema" do
    expect(uploaders).to include("FormFileUploader", "ImageUploader", "PdfUploader", "ProfileUploader")
  end

  uploaders.each do |nome|
    it "#{nome} grava o cache fora do checkout" do
      uploader = nome.constantize.new
      File.open(Rails.root.join("spec/fixtures/user.png")) { |arquivo| uploader.cache!(arquivo) }

      expect(File).to exist(uploader.file.path)
      expect(uploader.file.path).not_to start_with("#{Rails.root}/")
    end
  end

  # O CarrierWave procura o id do cache (numeros separados por hifen) no caminho
  # inteiro: uma raiz com esse formato faria toda entrada parecer vencida.
  it "usa uma raiz que o CarrierWave nao confunde com id de cache" do
    expect(UploadRoot.atual).not_to match(/\d+-\d+-\d+/)
  end
end
