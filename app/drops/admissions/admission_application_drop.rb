# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

class Admissions::AdmissionApplicationDrop < ActiveRecordAttributesDrop
  # O resumo do link que confirma a troca de e-mail. O token fica: é o código da
  # inscrição, que as mensagens ao candidato levam.
  hide_attributes :email_change_digest

  define_drop_relationship :admission_process, Admissions::AdmissionProcessDrop
end
