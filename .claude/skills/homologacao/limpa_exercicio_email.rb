# frozen_string_literal: true

# Apaga o que o exercicio_email_inscricao.rb deixou na copia: a inscricao de
# teste, o formulario preenchido dela e as linhas de notification_logs das
# mensagens do exercicio. Roda NO SERVIDOR, pela funcao `runner` do bloco de
# variaveis de "Exercicio de e-mail da inscricao", no SKILL.md, que devolve o
# codigo de saida:
#
#   runner limpa_exercicio_email.rb
#
# So alcanca o que leva o marcador: inscricao cujo nome comeca por
# ZZ-TESTE-HOMOLOG e cujo e-mail e zz-teste-homolog...@example.com, e mensagem
# cujo assunto ou destinatario cita esse endereco. Imprime contagens, nunca
# conteudo, e sai com erro se sobrar inscricao com o marcador.
require "etc"
conta = Etc.getpwuid(Process.uid).name
abort "Conta sem 'staging': #{conta}. Nada apagado." unless conta.include?("staging")

MARCA = "ZZ-TESTE-HOMOLOG"
ENDERECO = "zz-teste-homolog%@example.com"

inscricoes = Admissions::AdmissionApplication
  .where("name LIKE ?", "#{MARCA}%").where("email LIKE ?", ENDERECO)
formularios = inscricoes.filter_map(&:filled_form)
apagadas = inscricoes.count
inscricoes.each(&:destroy!)
# A candidatura so faz belongs_to do formulario preenchido, sem dependent.
formularios.each { |formulario| formulario.reload.destroy! }

mensagens = NotificationLog.where("subject LIKE :e OR `to` LIKE :e", e: "%zz-teste-homolog%")
registradas = mensagens.count
mensagens.delete_all

restam = Admissions::AdmissionApplication.where("name LIKE ?", "#{MARCA}%").count
puts "inscricoes_apagadas=#{apagadas} formularios_apagados=#{formularios.size} " \
     "mensagens_apagadas=#{registradas} inscricoes_com_o_marcador_restantes=#{restam}"
abort "Sobrou inscricao com o marcador e outro e-mail: apague-a pela tela." unless restam.zero?
