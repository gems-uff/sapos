# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# O campo que se atualiza dentro de um subformulario (update_columns) pede ao
# servidor o campo novo por POST render_field, no scaffold da linha, e diz em
# scope onde a linha esta no formulario pai:
# [scholarship_durations][12] e a alocacao 12 da matricula. A gem nao confere
# se o scope segue o formato que as telas montam.
#
# Aqui o scope so anda como as telas o montam: cada parte e associacao da
# classe do registro em que esta (a classe do proprio registro, entao vale
# tambem depois de associacao polimorfica); o registro que tem id tem de ser um
# que o Ability deixa ler; e o do fim tem de ser do modelo do scaffold que
# responde, porque a coluna e dele.
#
# A leitura e conferida no registro guardado no banco. A linha gravada que o
# formulario manda de volta chega aqui como copia em memoria, com os dados do
# banco e os do formulario por cima, e responde new_record?. Linha nova nao tem
# id, e id que nao existe no banco nao tem o que ler: as duas passam.
#
# O scope fora do formato da nil, a resposta da gem para a parte que nao
# existe: o campo sai de um registro novo do proprio scaffold. Nao pode ser
# recusa: o formulario que cria aluno e matricula a partir da candidatura manda
# um scope que nao segue o formato (_enrollment), e depende desse nil. O
# registro que o usuario nao le nao chega ao campo.
#
# O metodo substitui o da gem, sem super: quem a atualizar compara os dois.
#
# Prepend no modulo, porque ele e incluido em cada controller pela chamada
# active_scaffold e ficaria na frente de um metodo do ApplicationController.
# protected como na gem: publico, viraria acao em todo controller.
module ActiveScaffoldRenderFieldScope
  protected
    def find_from_scope(parent, scope)
      parts = scope[1..-2].split("][")
      record = parent

      while parts.present?
        association = record.class.reflect_on_association(parts.shift)
        return if association.nil?

        record = record_in_scope(record, association, parts)
        return unless record && readable_in_scope?(record)
      end

      record if record.is_a?(self.class.active_scaffold_config.model)
    end

  private
    # Na colecao, a parte seguinte e o id da linha: o do banco, ou o provisorio
    # da linha nova, que a gem guarda em @new_records.
    def record_in_scope(record, association, parts)
      associated = record.public_send(association.name)
      return associated unless association.collection?

      id = parts.shift.to_i
      associated.find { |child| child.id == id } || @new_records&.dig(association.klass, id.to_s)
    end

    def readable_in_scope?(record)
      return true if record.id.nil?

      stored = record.new_record? ? record.class.unscoped.find_by(id: record.id) : record
      stored.nil? || stored.authorized_for?(crud_type: :read)
    end
end

ActiveScaffold::Actions::Core.prepend(ActiveScaffoldRenderFieldScope)
