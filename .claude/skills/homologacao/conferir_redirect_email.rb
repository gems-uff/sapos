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
# Sem argumento, o codigo diz o estado: 0 travada, 1 destravada, 2 AUSENTE, 3 a
# tela nao listou nada.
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

# Antes de carregar a base: `abort` e excecao saem 1, o codigo de "destravada".
conferido = false
at_exit do
  next if conferido

  warn $!.full_message unless $!.nil? || $!.is_a?(SystemExit)
  warn "redirect_email: NAO CONFERIDO. Isto nao e veredito; nao dispare nada."
  exit NAO_CONFERIDO
end

ESPERADO = ARGV[0]&.to_sym
unless [nil, :travada, :destravada].include?(ESPERADO) && ARGV.size <= 1
  abort "uso: conferir_redirect_email.rb [travada|destravada]"
end

SEM_SAIDA = true
require_relative "explore_common"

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

  alvo = linhas.find { |cells| cells.include?("redirect_email") }
  return [:ausente, "AUSENTE -> nil -> PERIGO: envia ao destinatario real. Nao dispare nada."] if alvo.nil?

  valor = alvo[alvo.index("redirect_email") + 1].to_s
  if ["", "-", "–"].include?(valor)
    return [:travada, "presente e VAZIA -> \"\" -> trava mestra, nada envia."]
  end

  [:destravada, "presente com ENDERECO (@#{valor.split("@").last}) -> redireciona tudo para ele."]
end

driver = build_driver
begin
  estado, descricao = estado_da_trava(driver, Selenium::WebDriver::Wait.new(timeout: 30))
ensure
  driver.quit
end

conferido = true
puts "redirect_email: #{descricao}"
$stdout.flush
exit CODIGOS.fetch(estado) if ESPERADO.nil?
exit 0 if estado == ESPERADO

warn "PARE: esperava #{ESPERADO}, e a copia esta #{estado}."
exit OUTRO_ESTADO
