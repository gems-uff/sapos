# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# Reason: com o config.paranoid o Lockable devolve sempre a mensagem de
# credencial invalida, que no POST de login nao deve dizer que a conta esta
# bloqueada. Mas a estrategia do cookie de "lembrar de mim" tambem falha por
# esse caminho, e quem so tem o cookie, sem digitar nada, ficava sem saber por
# que nao entra. Ela e a unica que sabe que a conta e a do cookie, entao
# troca a mensagem so quando a requisicao nao e o POST de login (a chave
# devise.allow_params_authentication, a mesma de auth_attempt_log.rb); o POST
# com o cookie de conta bloqueada no navegador continua com a mensagem comum.
# Depende do `validate` privado de Devise::Strategies::Authenticatable.
require "devise/strategies/rememberable"

module SaposRememberableLockedMessage
  private
    def validate(resource, &block)
      resultado = super
      fail!(:locked) if !resultado && resource&.access_locked? && !env["devise.allow_params_authentication"]
      resultado
    end
end

Devise::Strategies::Rememberable.prepend(SaposRememberableLockedMessage)
