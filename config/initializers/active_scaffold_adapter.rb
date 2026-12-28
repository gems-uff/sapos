# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# O link que abre dentro da lista ou numa janela pede ao servidor, em adapter, o
# envoltorio da resposta. O SAPOS aceita dois, os que o JavaScript da gem manda:
# _list_inline_adapter e _popup_adapter. Fora deles a resposta sai sem
# envoltorio, como a do pedido comum. A regra vale antes da acao, e nao so no
# render, porque a lista tambem consulta o parametro para escolher o que desenha.
#
# O prepend e no modulo da gem, e nao em ActionController::Base: a gem entra na
# Base por prepend, num on_load que roda depois do que se registra aqui, e outro
# prepend na Base ficaria atras do dela.
#
# Ao atualizar a gem, confira se o JavaScript dela segue mandando so esses dois
# nomes e se e ainda este modulo que embrulha a resposta.
# spec/requests/scaffold_adapter_spec.rb cobra a regra e a ordem.
module ActiveScaffoldAdapter
  ADAPTERS = %w[_list_inline_adapter _popup_adapter].freeze

  private
    def process_action(*)
      params.delete(:adapter) if self.class.uses_active_scaffold? && ADAPTERS.exclude?(params[:adapter])
      super
    end
end

ActiveSupport.on_load(:action_controller) do
  require "active_scaffold/extensions/action_controller_rendering"
  ActiveScaffold::ActionController.prepend(ActiveScaffoldAdapter)
end
