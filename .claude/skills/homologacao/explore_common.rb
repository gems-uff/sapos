# frozen_string_literal: true
# Base compartilhada da homologação exploratória: sobe o Chrome, loga (lendo a
# senha da env var, como os scripts de captura) e oferece helpers de screenshot.
# NAO imprime a senha. Screenshots vao para EXPLORE_OUT (contêm dado real, então
# aponte para fora do repositório).
#
#   require_relative "explore_common"   # a partir de um script na mesma pasta

require "selenium-webdriver"
require_relative "navegador"
require "json"
require "fileutils"

BASE = (ENV["SAPOS_STAGING_URL"] || abort("defina SAPOS_STAGING_URL")).sub(%r{/\z}, "")
USER = ENV["SAPOS_STAGING_USER"] || abort("defina SAPOS_STAGING_USER")
PASS = ENV["SAPOS_STAGING_PASS"] || abort("defina SAPOS_STAGING_PASS")
# Trava contra produção (ver "SAPOS_STAGING_URL ... têm de conter staging" na
# SKILL.md): vale para todo script que carrega esta base.
abort "URL sem 'staging': #{BASE}" unless BASE.include?("staging")

# Sem default: um diretório fixo aqui apontaria para a captura de uma rodada
# antiga e misturaria as saídas de rodadas diferentes. Script que não grava nada
# define SEM_SAIDA antes de carregar esta base, e dispensa a variável.
unless defined?(SEM_SAIDA)
  OUT = ENV["EXPLORE_OUT"].to_s.strip
  abort "defina EXPLORE_OUT com o diretório da rodada (fora do repositório)" if OUT.empty?
  FileUtils.mkdir_p(OUT)
end

# Variavel sem default: o valor e dado da instalacao (um processo seletivo, por
# exemplo), e um padrao fixado aqui miraria registro que outra instalacao nao
# tem. `como` diz onde achar o valor.
def env_obrigatoria(nome, como)
  valor = ENV[nome].to_s.strip
  abort "defina #{nome}: #{como}" if valor.empty?
  valor
end

def build_driver
  novo_driver(largura: 1440, altura: 1600)
end

def login(driver, wait)
  driver.navigate.to("#{BASE}/users/sign_in")
  wait.until { driver.find_element(id: "user_email") }
  driver.find_element(id: "user_email").send_keys(USER)
  field = driver.find_element(id: "user_password")
  field.send_keys(PASS)
  field.submit
  wait.until { !driver.current_url.include?("sign_in") }
  puts "login ok -> #{driver.current_url}"
end

# O papel ativo (actual_role) fica GRAVADO no usuario e atravessa execucoes: uma
# sonda que nao troca herda o que a ultima captura deixou. Como a captura do
# aluno costuma rodar por ultimo, a sonda seguinte navega como aluno e nao acha
# link de edicao nenhum -- e o sintoma parece "a tela sumiu", nao "papel errado".
def papel_ativo(driver)
  driver.execute_script(
    "var s = document.querySelector(\"form[action*='change_role'] select[name='role_id']\");" \
    "return s ? s.options[s.selectedIndex].text.trim() : null;"
  )
rescue StandardError
  nil
end

# O combo so e renderizado para contas com dois ou mais papeis.
def switch_role!(driver, wait, role_name)
  driver.navigate.to("#{BASE}/")
  wait.until { driver.execute_script("return document.readyState") == "complete" }
  select_el = begin
    driver.find_element(css: "form[action*='change_role'] select[name='role_id']")
  rescue Selenium::WebDriver::Error::NoSuchElementError
    abort "Combo de troca de papel ausente. A conta #{USER} precisa de pelo " \
          "menos dois papeis para que ele seja renderizado."
  end
  disponiveis = select_el.find_elements(tag_name: "option").map { |o| o.text.strip }
  unless disponiveis.include?(role_name)
    abort "Papel #{role_name.inspect} nao esta entre os da conta: #{disponiveis.inspect}"
  end

  Selenium::WebDriver::Support::Select.new(select_el).select_by(:text, role_name)
  # O select tem onchange: this.form.submit(), entao a troca ja foi submetida.
  wait.until { driver.execute_script("return document.readyState") == "complete" }

  # Conferir e o ponto: POST aceito nao garante papel trocado.
  driver.navigate.to("#{BASE}/")
  wait.until { driver.execute_script("return document.readyState") == "complete" }
  ativo = papel_ativo(driver)
  abort "Troca de papel nao pegou: esperado #{role_name.inspect}, ativo #{ativo.inspect}" if ativo != role_name
  puts "papel ativo: #{ativo}"
end

def settle(driver, wait)
  wait.until { driver.execute_script("return document.readyState") == "complete" }
  wait.until { driver.execute_script("return (typeof jQuery === 'undefined') || jQuery.active === 0") }
rescue Selenium::WebDriver::Error::TimeoutError
  # segue mesmo assim; o screenshot dirá o estado
end

def abre(driver, wait, caminho)
  driver.navigate.to("#{BASE}#{caminho}")
  settle(driver, wait)
end

# Preenche e envia o formulario da pagina que contem o elemento `ancora`. O
# envio e o requestSubmit: confere a validade como o clique no botao.
def envia_formulario(driver, wait, ancora, valores)
  enviado = driver.execute_script(<<~JS, ancora, valores)
    var form = document.querySelector(arguments[0]).closest('form');
    var valores = arguments[1];
    Object.keys(valores).forEach(function (seletor) {
      var el = form.querySelector(seletor);
      el.value = valores[seletor];
      ['input', 'change', 'keyup'].forEach(function (n) {
        el.dispatchEvent(new Event(n, { bubbles: true }));
      });
    });
    window.onbeforeunload = null;
    if (!form.checkValidity()) return false;
    form.requestSubmit();
    return true;
  JS
  sleep 3
  settle(driver, wait)
  enviado
end

# Entra na inscricao pela tela do edital, com o e-mail e o codigo recebido. Passa
# pelo reCAPTCHA, que tem de estar desligado na instancia.
def entrar_na_inscricao(driver, wait, processo, email, codigo)
  abre(driver, wait, "/admissions/#{processo}")
  envia_formulario(driver, wait, "#recover-email", "#recover-email" => email, ".token-field" => codigo)
end

# Abre o formulario publico de uma pre-inscricao de teste, que e so de quem tem o
# codigo dela. O codigo vem da mensagem que o `exercicio_email_inscricao.rb pre`
# provoca; nao o imprima.
def abrir_formulario_de_inscricao(driver, wait, processo)
  como = "da pre-inscricao de teste feita com exercicio_email_inscricao.rb pre"
  email = env_obrigatoria("SAPOS_INSCRICAO_EMAIL", "endereco #{como}")
  codigo = env_obrigatoria("SAPOS_INSCRICAO_CODIGO", "codigo #{como}, que chega na caixa de teste")
  entrar_na_inscricao(driver, wait, processo, email, codigo)
  return if driver.current_url.end_with?("/edit") && driver.find_elements(id: "apply_form").any?

  abort "o formulario nao abriu em #{processo}. O processo esta aberto (abrir_processo_seletivo.rb), " \
        "o reCAPTCHA desligado, e o codigo e de uma pre-inscricao ainda nao enviada?"
end

# O codigo da inscricao e a credencial dela: quem o tem abre a inscricao. Ele
# esta no endereco e na tela da inscricao, e do endereco passa para as mensagens
# de console. O que a sonda grava sai por grava_json, os erros de console por
# console_severe, e a imagem por mascara_codigo_da_inscricao; texto da pagina que
# a sonda imprime passa por mascara_codigo.
CODIGO_DA_INSCRICAO = /[A-Z0-9]{6}-[A-Z0-9]{6}-[A-Z0-9]{6}/

# Tira do texto o codigo, o link da troca de e-mail e o token e o e-mail que
# venham na query string. `com_identificador` deixa os seis primeiros caracteres
# do codigo, que nao abrem nada e dizem de que inscricao se trata; eles mudam de
# um lado para o outro da rodada, entao no que se compara nao entram.
def mascara_codigo(texto, com_identificador: false)
  texto.to_s
    .gsub(CODIGO_DA_INSCRICAO) { |codigo| com_identificador ? "#{codigo[0, 6]}-…" : "REDACTED" }
    .gsub(%r{(email_change(?:/|%2F))[\w-]+}i, '\1REDACTED')
    .gsub(PARAMETRO_COM_DADO, '\1REDACTED')
end

# token e e-mail na query string, tambem quando o endereco vem codificado dentro
# de outro, como na pagina de erro do Firefox (about:neterror?...&u=<endereco>).
PARAMETRO_COM_DADO = /
  ((?:[?&]|%3F|%26)(?:(?!%3D|%26)[^=&\s"'\\])*?(?:token|email)(?:(?!%3D|%26)[^=&\s"'\\])*(?:=|%3D))
  (?:(?!%26)[^&\s"'\\])+
/xi

# A excecao do Selenium pode citar o endereco da pagina, e nele o codigo: o
# Firefox o faz quando a conexao cai. Mascarado no to_s, ele nao sai nem no que a
# sonda imprime ou grava com e.message, nem no que o Ruby imprime ao terminar.
module MensagemSemCodigo
  def to_s = mascara_codigo(super)
end
Exception.prepend(MensagemSemCodigo)

# Grava o relatorio da sonda em EXPLORE_OUT, sem o codigo. Devolve o caminho.
def grava_json(nome, relatorio)
  caminho = File.join(OUT, nome)
  File.write(caminho, mascara_codigo(JSON.pretty_generate(relatorio)))
  caminho
end

# Troca na pagina o codigo da inscricao por REDACTED, para ele nao sair na
# imagem. Chame antes do shot, e so depois de ler da pagina o que a sonda mede.
def mascara_codigo_da_inscricao(driver)
  driver.execute_script(<<~JS, CODIGO_DA_INSCRICAO.source)
    var codigo = new RegExp(arguments[0], 'g');
    var textos = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT);
    while (textos.nextNode()) {
      textos.currentNode.nodeValue = textos.currentNode.nodeValue.replace(codigo, 'REDACTED');
    }
    document.querySelectorAll('input, textarea').forEach(function (campo) {
      if (campo.type !== 'file') campo.value = campo.value.replace(codigo, 'REDACTED');
    });
  JS
end

# Os campos que o navegador recusaria se o formulario fosse enviado agora, com o
# motivo que ele da. Em formulario ainda por preencher sao so os obrigatorios em
# branco: quem diz que houve recusa e o desfecho, depois do envio.
def campos_invalidos(driver, ancora)
  driver.execute_script(<<~JS, ancora)
    var alvo = document.querySelector(arguments[0]);
    var form = alvo ? alvo.closest('form') : null;
    var campos = form ? Array.from(form.querySelectorAll('input:invalid, select:invalid, textarea:invalid')) : [];
    return campos.map(function (e) {
      var li = e.closest('li.form-element') || e.closest('li');
      var lab = li ? li.querySelector('dt label, label') : null;
      return (lab ? lab.textContent.trim().slice(0, 40) : e.name) + ' (' + e.validationMessage + ')';
    }).filter(function (texto, i, todos) { return todos.indexOf(texto) === i; });
  JS
end

TETO_DA_RESPOSTA = 60

# Clica em enviar no formulario da inscricao e devolve [desfecho, detalhes]:
#
#   barrado       o navegador nao deixou sair; os campos e o motivo de cada um
#   aceito        o servidor respondeu com o aviso de sucesso
#   recusado      o servidor devolveu o formulario com o painel de erro
#   alerta        o servidor respondeu com alerta: recusa sem gravar, ou envio
#                 gravado cuja mensagem nao saiu
#   erro          resposta HTTP 4xx ou 5xx
#   sem_resposta  a pagina nao mudou ate o teto, e nenhum campo esta invalido
#   indefinido    a pagina mudou, sem aviso, painel nem alerta
#
# "aceito" e o que a tela diz: que a inscricao foi gravada se confirma relendo o
# registro.
def envia_inscricao(driver, wait)
  botao = driver.find_elements(id: "submit").select(&:displayed?).last
  abort "sem botao de enviar em #{mascara_codigo(driver.current_url)}" if botao.nil?

  console_severe(driver) # drena o que e de antes do clique
  driver.manage.timeouts.page_load = TETO_DA_RESPOSTA
  # A marca some quando outra pagina carrega: enquanto ela esta la, nada foi
  # respondido, e o endereco sozinho nao separa os casos.
  driver.execute_script("window.antesDoEnvio = true; window.onbeforeunload = null;" \
                        "arguments[0].scrollIntoView({block:'center'})", botao)
  barrados = []
  if clicou_e_mudou_de_pagina?(driver, botao) { (barrados = campos_invalidos(driver, "#submit")).any? }
    sleep 1 # os ready da pagina nova
    settle(driver, wait)
    le_resposta(driver)
  elsif barrados.any?
    ["barrado", barrados]
  else
    ["sem_resposta", console_severe(driver)]
  end
ensure
  driver.manage.timeouts.page_load = 300 # o padrao do WebDriver
end

# Clica e espera a pagina mudar, ou o bloco dizer que ela nao vai mudar.
def clicou_e_mudou_de_pagina?(driver, botao)
  fim = Process.clock_gettime(Process::CLOCK_MONOTONIC) + TETO_DA_RESPOSTA
  botao.click
  loop do
    return true unless driver.execute_script("return !!window.antesDoEnvio")
    return false if yield || Process.clock_gettime(Process::CLOCK_MONOTONIC) > fim

    sleep 0.5
  end
rescue Selenium::WebDriver::Error::TimeoutError
  false # o servidor nao respondeu: o driver desistiu e parou a carga
end

def le_resposta(driver)
  status, painel, alerta, aviso = driver.execute_script(<<~JS)
    #{JS_PRIMEIRO_VISIVEL}
    var navegacao = performance.getEntriesByType('navigation')[0];
    var painel = primeiroVisivel('#errorExplanation, .errorExplanation');
    // O layout sempre traz o .notice, vazio quando nao ha aviso.
    return [navegacao ? navegacao.responseStatus : 0, painel ? painel.innerText.trim() : '']
      .concat(['#error_login', '.notice'].map(function (seletor) {
        return Array.from(document.querySelectorAll(seletor))
          .map(function (e) { return e.innerText.trim(); }).join(' ').trim();
      }));
  JS
  linhas = ->(texto) { texto.lines.map { |linha| mascara_codigo(linha.strip) }.reject(&:empty?).first(10) }
  if status.to_i >= 400 then ["erro", ["HTTP #{status}"]]
  elsif !painel.empty? then ["recusado", linhas.(painel)]
  elsif !alerta.empty? && aviso.empty? then ["alerta", linhas.(alerta)]
  elsif !aviso.empty? then ["aceito", linhas.("#{aviso}\n#{alerta}")]
  else ["indefinido", []]
  end
end

def shot(driver, name)
  height = driver.execute_script(
    "return Math.max(document.body.scrollHeight, document.documentElement.scrollHeight)"
  ).to_i rescue 1600
  driver.manage.window.resize_to(1440, [[height + 120, 900].max, 6000].min)
  path = File.join(OUT, "#{name}.png")
  driver.save_screenshot(path)
  driver.manage.window.resize_to(1440, 1600)
  puts "  screenshot: #{name}.png"
  path
end

# JS, para interpolar no script da sonda: o primeiro elemento VISIVEL entre todos
# os do seletor, ou null. O active_scaffold deixa no DOM, oculto, um painel com o
# erro generico: querySelector devolve o primeiro, e se for esse o painel visivel
# logo abaixo se perde -- o nil da sonda se le como "salvou".
JS_PRIMEIRO_VISIVEL = <<~JS
  function primeiroVisivel(seletor) {
    return Array.from(document.querySelectorAll(seletor)).find(function (e) {
      return e.offsetParent !== null && getComputedStyle(e).display !== 'none';
    }) || null;
  }
JS

# Texto do primeiro painel de erro visivel, ou nil. O #error_explanation e o das
# telas do Devise e da inscricao em disciplinas; o .errorExplanation, das do
# active_scaffold e das publicas da selecao.
def erro_visivel(driver)
  driver.execute_script(<<~JS)
    #{JS_PRIMEIRO_VISIVEL}
    var e = primeiroVisivel('.error-message, .errorExplanation, #error_explanation');
    return e ? e.innerText.trim() : null;
  JS
end

def console_severe(driver)
  driver.logs.get(:browser)
    .select { |m| m.level == "SEVERE" }
    .map { |m| mascara_codigo(m.message.to_s.lines.first.to_s.strip) }
    .uniq
rescue StandardError
  []
end
