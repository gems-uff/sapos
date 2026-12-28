# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# A condição de formulário de um cadastro só é escolhida, trocada ou removida
# por quem pode alterar FormCondition no Ability. Para os demais a coluna é só
# leitura: o active_scaffold pergunta ao registro, coluna a coluna, antes de
# gravar e antes de desenhar o campo, e o resto do cadastro segue editável. O
# cadastro mostra a condição em vigor com show_unauthorized_columns.
#
# A resposta fica no authorized_for?, e não num form_condition_authorized?: a
# ponte do CanCan só consulta esse método quando o Ability nega o registro.
module FormConditionGuardConcern
  extend ActiveSupport::Concern

  def authorized_for?(options = {})
    if options[:column].to_s == "form_condition" &&
        %i[create update].include?(options[:crud_type]) &&
        !current_ability&.can?(:update, Admissions::FormCondition)
      return options[:reason] ? [false, nil] : false
    end
    super
  end
end
