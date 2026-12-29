# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class ProfileUploader < FormFileUploader
  def url
    "#{ENV['RAILS_RELATIVE_URL_ROOT']}/files/#{model.photo_before_type_cast}"
  end

  def extension_allowlist
    %w(jpg jpeg gif png)
  end

  def content_type_allowlist
    %w(image/jpeg image/gif image/png)
  end

  # O arquivo vazio nao tem conteudo que denuncie o tipo e passa nas duas
  # listas; quem o recusa e o tamanho minimo. O maximo fica no Student
  # (photo_size_within_limit), com a mensagem dele. O fim explicito e
  # necessario: o CarrierWave le o max da faixa, que 1.. nao tem.
  def size_range
    1..Float::INFINITY
  end

  # O motivo por que o envio direto recusaria um arquivo que outro uploader ja
  # guardou, ou nil se ele seria aceito. O retrieve_from_store! so busca o
  # arquivo, sem conferir listas nem tamanho: quem o usa com arquivo de outro
  # uploader pergunta aqui antes. Quem confere e o proprio cache!, numa
  # instancia descartavel e sobre um arquivo em disco, como no envio: o de zero
  # byte que so esta na memoria o cache! ignora, sem conferir nada.
  def refusal_reason(stored_file)
    trial = self.class.new(model, mounted_as)
    Tempfile.create("foto", binmode: true) do |tempfile|
      tempfile.write(stored_file.read)
      tempfile.flush
      trial.cache!(ActionDispatch::Http::UploadedFile.new(
        tempfile:, type: stored_file.content_type,
        # Sem nome guardado, vale como nome sem extensao, que as listas recusam.
        filename: stored_file.original_filename.to_s
      ))
    end
    nil
  rescue CarrierWave::IntegrityError => e
    e.message
  ensure
    trial&.discard_cache
  end

  protected
    # Apaga o arquivo em cache e a pasta que o cache! criou para ele.
    def discard_cache
      # Sem arquivo em cache, cache_path(nil) e a raiz do cache, de todos.
      return unless cached?

      directory = cache_path(nil)
      remove!
      cache_storage.delete_dir!(directory)
    end
end
