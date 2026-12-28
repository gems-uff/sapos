# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

module VersionsHelper
  # As colunas que o detalhe da versão não mostra, pelo nome inteiro; tudo o
  # mais aparece. Coluna nova que dê acesso a alguma coisa entra aqui, e a que
  # sair do esquema fica: a versão antiga ainda a guarda (hashed_password, salt).
  HIDDEN_CREDENTIALS = %w[
    encrypted_password reset_password_token confirmation_token unlock_token
    invitation_token access_token token email_change_digest hashed_password salt
  ].freeze
  HIDDEN_NOISE = %w[
    created_at updated_at sign_in_count current_sign_in_at last_sign_in_at
    current_sign_in_ip last_sign_in_ip remember_created_at
  ].freeze
  HIDDEN_ATTRIBUTES = (HIDDEN_CREDENTIALS + HIDDEN_NOISE).freeze

  def item_type_column(record, column)
    I18n.t("activerecord.models.#{record.item_type.underscore}.one")
  end

  def current_object_column(record, column)
    object_id = record.item_id.to_i
    model_str = record.item_type
    model = model_str.constantize
    if model.find_by_id(object_id).nil?
      I18n.t("activerecord.attributes.version.current_object_destroyed")
    else
      begin
        path = send((model_str.underscore + "_path").to_sym, object_id)
        link_to(h(model.find(object_id).to_label), path) if object_id != 0
      rescue NoMethodError
        I18n.t("activerecord.attributes.version.relationship_object") if
          object_id != 0
      end
    end
  end

  def event_column(record, column)
    I18n.t("activerecord.attributes.version.event_options.#{record.event}")
  end

  def user_column(record, column)
    user_id = record.whodunnit.to_i
    link_to(h(User.find(user_id).name), user_path(User.find(user_id))) if
      user_id != 0
  end

  def created_at_column(record, column)
    record.created_at.strftime("%d/%m/%Y às %H:%M")
  end

  def old_version_show_column(record, column)
    return if record.object.blank?

    lines = version_attributes(record.object)
    return I18n.t("activerecord.attributes.version.old_version_unreadable") if lines.nil?

    content_tag(:div, lines.join("\n"), style: "white-space: pre-wrap;")
  end

  private
    # O objeto da versão é lido pelos nós do YAML, sem montar os valores: versão
    # antiga pode citar classe que não existe mais. Nil quando não é YAML de um
    # registro.
    def version_attributes(yaml)
      document = Psych.parse(yaml)
      return unless document && document.root.is_a?(Psych::Nodes::Mapping)

      repeated = document.grep(Psych::Nodes::Scalar).select(&:anchor).index_by(&:anchor)
      version_mapping_lines(document.root, repeated)
    rescue Psych::SyntaxError
      nil
    end

    def version_mapping_lines(mapping, repeated)
      mapping.children.each_slice(2).filter_map do |key, node|
        name = version_value(key, repeated).delete_prefix(":")
        next if HIDDEN_ATTRIBUTES.include?(name)

        value = version_value(node, repeated)
        "#{name}: #{value}" if value.present?
      end
    end

    def version_value(node, repeated)
      case node
      when Psych::Nodes::Scalar
        node.plain && %w[~ null].include?(node.value) ? "" : node.value
      when Psych::Nodes::Mapping
        version_mapping_lines(node, repeated).join(", ")
      when Psych::Nodes::Sequence
        node.children.map { |child| version_value(child, repeated) }.join(", ")
      else
        # O valor repetido no registro (a mesma data em duas colunas)
        repeated[node.anchor]&.value.to_s
      end
    end
end
