# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class UserDrop < ActiveRecordAttributesDrop
  # A senha, os tokens de acesso e o rastro de login. Coluna nova de segredo
  # entra aqui (spec/requests/email_template_secrets_spec.rb cobra a decisão).
  hide_attributes :encrypted_password,
    :confirmation_token, :invitation_token, :reset_password_token, :unlock_token,
    :reset_password_sent_at, :remember_created_at,
    :sign_in_count, :current_sign_in_at, :last_sign_in_at,
    :current_sign_in_ip, :last_sign_in_ip,
    :failed_attempts, :locked_at
end
