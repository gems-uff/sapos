# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# O rodape do subformulario do active_scaffold oferece "Adicionar Existente"
# quando ha no banco linha com a chave do pai nula (allow_add_existing, ligado
# em toda coluna). No SAPOS a linha nasce dentro do registro a que pertence, e
# linha sem pai e defeito do dado: o link a oferecia a todos os registros do
# cadastro, derrubava o formulario quando o rotulo dela usa o pai, ou abria um
# seletor com as linhas dos outros registros, que mudavam de dono.
#
# Aqui so oferece existente a associacao em que quem guarda a chave e o proprio
# registro do formulario (belongs_to), onde o link troca o registro escolhido,
# como a configuracao do processo de ranking. A linha que guarda a chave do pai
# (has_many e has_one) so entra como nova. O allow_add_existing desligado na
# coluna continua valendo.
#
# Prepend no modulo de helper: o metodo e publico na gem e continua publico.
module ActiveScaffoldAddExisting
  def column_show_add_existing(column, record = nil)
    column.association.belongs_to? && super
  end
end

ActiveScaffold::Helpers::FormColumnHelpers.prepend(ActiveScaffoldAddExisting)
