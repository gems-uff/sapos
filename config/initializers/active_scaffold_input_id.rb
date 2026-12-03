# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# O id que ActiveScaffold::Helpers::FormColumnHelpers#active_scaffold_input_options
# gera para o campo passa pelo clean_id da propria gem: so letra, digito, "-" e
# "_" ficam. Os ids que a gem produz normalmente ja sao assim e nao mudam. O id
# que quem chama passa em options fica como veio.
#
# Prepend no modulo de helper: o metodo e publico na gem e continua publico.
module ActiveScaffoldInputId
  def active_scaffold_input_options(column, scope = nil, options = {})
    id_informado = options.key?(:id)
    resultado = super
    return resultado if id_informado

    resultado[:id] = clean_id(resultado[:id].to_s)
    if resultado[:collapsible_id]
      resultado[:collapsible_id] = clean_id(resultado[:collapsible_id].to_s)
    end
    resultado
  end
end

ActiveScaffold::Helpers::FormColumnHelpers.prepend(ActiveScaffoldInputId)
