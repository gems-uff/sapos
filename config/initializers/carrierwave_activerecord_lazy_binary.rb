# frozen_string_literal: true

# A storage do fork carrierwave-activerecord busca a linha inteira de
# carrier_wave_files ao montar o uploader, mesmo para perguntar se ha arquivo.
# Numa consolidacao de fase, o conteudo de todos os arquivos dos candidatos
# ficava em memoria ate o fim da requisicao (#804).
#
# Aqui a linha vem sem a coluna binary, que e buscada a cada leitura e nao fica
# guardada no registro. Sai junto com o fork.
module CarrierWaveActiveRecordLazyBinary
  module Fetch
    def fetch!(identifier)
      model = CarrierWave::Storage::ActiveRecord::ActiveRecordFile
      new(model.select(model.column_names - ["binary"])
        .where(medium_hash: identifier).first)
    end
  end

  module Content
    def binary
      return super if has_attribute?(:binary)
      self.class.where(id: id).pick(:binary)
    end
  end
end

CarrierWave::Storage::ActiveRecord::File.singleton_class.prepend(
  CarrierWaveActiveRecordLazyBinary::Fetch
)
CarrierWave::Storage::ActiveRecord::ActiveRecordFile.prepend(
  CarrierWaveActiveRecordLazyBinary::Content
)
