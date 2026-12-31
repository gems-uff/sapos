# frozen_string_literal: true

# Le o valor VIVO de CustomVariable.redirect_email na tela de Variaveis e diz em
# qual dos tres estados da tabela verdade do SKILL.md a copia esta. E o passo 0
# de qualquer escrita em homologacao, e nao substitui a leitura pela tela quando
# o resultado for PERIGO -- ai a decisao e do mantenedor.
#
#   bundle exec ruby conferir_redirect_email.rb [travada|destravada]
#
# Com o estado esperado, sai 0 so quando a copia esta nele: e a forma de usar em
# bloco de comandos, porque nenhuma falha (nem script que o Ruby nao achou, que
# sai 1) passa por conferencia. Outro estado sai 5.
#
# Sem argumento, o codigo diz o estado: 0 travada, 1 destravada, 2 AUSENTE, 3 sem
# medida (a tela nao listou nada, ou listou a variavel mais de uma vez).
#
# Nas duas formas, 4 e "nao conferido": argumento errado, variavel de ambiente
# faltando, login recusado, navegador que caiu.
#
# SO LEITURA, e nao grava nada: dispensa EXPLORE_OUT. Nao imprime o endereco
# inteiro: so o dominio, que basta para reconhecer o alias de teste sem copiar
# dado de contato para o terminal.

CODIGOS = { travada: 0, destravada: 1, ausente: 2, sem_medida: 3 }.freeze
NAO_CONFERIDO = 4
OUTRO_ESTADO = 5

# Lido na linha de comando; nil sem argumento.
def estado_esperado(argumentos)
  esperado = argumentos.first&.to_sym
  return esperado if argumentos.size <= 1 && [nil, :travada, :destravada].include?(esperado)

  abort "uso: conferir_redirect_email.rb [travada|destravada]"
end

# [estado, o que dizer dele]
def estado_da_trava(driver, wait)
  login(driver, wait)
  # Logo depois de reimportar a copia a conta tem um papel so, e o combo so
  # aparece com dois -- quem acrescenta o segundo e o preparar_aluno_de_teste.rb,
  # que ja escreve e por isso vem depois deste script.
  combo = driver.find_elements(css: "form[action*='change_role'] select[name='role_id']")
  switch_role!(driver, wait, "Administrador") if combo.any?
  driver.navigate.to("#{BASE}/custom_variables?per_page=200")
  settle(driver, wait)

  linhas = driver.execute_script(<<~JS)
    return Array.from(document.querySelectorAll("tr.record")).map(function (tr) {
      return Array.from(tr.querySelectorAll("td")).map(function (td) { return td.innerText.trim(); });
    });
  JS
  # Lista vazia e "nao li", nao "variavel ausente": papel sem acesso a tela
  # devolve zero linhas, e isso se leria como PERIGO.
  if linhas.empty?
    return [:sem_medida, "tela de Variaveis sem linhas (papel ativo: #{papel_ativo(driver).inspect}). Medida recusada."]
  end

  alvo, *repetidas = linhas.select { |cells| cells.include?("redirect_email") }
  if repetidas.any?
    return [:sem_medida, "#{repetidas.size + 1} linhas redirect_email na tela, e a aplicacao usa uma so. Medida recusada."]
  end
  return [:ausente, "AUSENTE -> nil -> PERIGO: envia ao destinatario real. Nao dispare nada."] if alvo.nil?

  valor = alvo[alvo.index("redirect_email") + 1].to_s
  if ["", "-", "–"].include?(valor)
    return [:travada, "presente e VAZIA -> \"\" -> trava mestra, nada envia."]
  end

  [:destravada, "presente com ENDERECO (@#{valor.split("@").last}) -> redireciona tudo para ele."]
end

# A falha tem codigo proprio: `abort` e excecao saem 1, que e "destravada". E ela
# e dita por ultimo, depois do rastro.
begin
  esperado = estado_esperado(ARGV)
  SEM_SAIDA = true
  require_relative "explore_common"

  driver = build_driver
  begin
    estado, descricao = estado_da_trava(driver, Selenium::WebDriver::Wait.new(timeout: 30))
  ensure
    driver.quit
  end
rescue StandardError, ScriptError, SystemExit => e
  warn e.full_message unless e.is_a?(SystemExit)
  warn "redirect_email: NAO CONFERIDO. Isto nao e veredito; nao dispare nada."
  exit NAO_CONFERIDO
end

puts "redirect_email: #{descricao}"
$stdout.flush
exit CODIGOS.fetch(estado) if esperado.nil?
exit 0 if estado == esperado

warn "PARE: esperava #{esperado}, e a copia esta #{estado}."
exit OUTRO_ESTADO
