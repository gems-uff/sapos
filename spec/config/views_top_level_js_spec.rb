# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A resposta em JavaScript e o <script> que chega por AJAX rodam no escopo
# global da página. Um `let`, `const` ou `class` solto ali vira declaração
# global, e a segunda resposta igual falha inteira, por redeclaração: a tela
# funciona no primeiro clique e para no segundo.
RSpec.describe "Declaracao solta nos scripts das views" do
  Reading = Struct.new(:loose, :illegible, :read)

  # As declarações soltas, os scripts que não deu para ler e quantos foram
  # achados de cada origem, nas views e no Ruby da aplicação ou de uma gem. O
  # molde de gerador fica de fora: não é Ruby, e não responde na página.
  def scan(root)
    reading = Reading.new([], [], Hash.new(0))
    files = Dir[File.join(root, "app/views/**/*.erb"), File.join(root, "{app,lib}/**/*.rb")].sort
    files.reject { |file| file.include?("/lib/generators/") }.each do |file|
      name = file.delete_prefix("#{root}/")
      unread = ->(error) { reading.illegible << "#{name}:#{error.line}: #{error.message}" }
      TopLevelJs.scripts(name, File.read(file)).each do |script|
        reading.read[script.origin] += 1
        TopLevelJs.declarations_in(script).each { |found| reading.loose << "#{name}:#{found.line}: #{found.keyword}" }
      rescue TopLevelJs::Illegible => error
        unread.(error)
      end
    rescue TopLevelJs::Illegible => error
      unread.(error)
    end
    reading
  end

  # O que fazer com cada achado; vazio se não houver nenhum.
  def advice(reading, gem: nil)
    fix = if gem
      "O script é da gem #{gem}, e não se edita aqui: fique na versão anterior dela, ou sobreponha o arquivo (a view, " \
      "copiada em app/views no mesmo caminho; o método, num initializer) com o corpo num bloco { }, e relate ao projeto dela:"
    else
      "Ponha o corpo do script num bloco { }:"
    end
    teach = "O analisador (spec/support/top_level_js.rb) não entendeu o script, e pode haver declaração solta nele. " \
            "#{gem ? "Ele é da gem #{gem}: leia-o" : "Escreva-o inteiro num texto só, com aspas e chaves fechadas ali, ou, se já está certo, leia-o"} " \
            "e ensine a forma ao analisador, com um caso neste spec:"
    messages = []
    messages << ["Declaração no nível superior do script, que vira global e derruba a segunda resposta da mesma página " \
                 "por redeclaração. #{fix}", *reading.loose] if reading.loose.any?
    messages << [teach, *reading.illegible] if reading.illegible.any?
    messages.map { |lines| lines.join("\n") }.join("\n\n")
  end

  it "nenhuma view nem helper do SAPOS tem" do
    reading = scan(Rails.root.to_s)
    message = advice(reading)

    expect(message).to be_empty, message
    # O percurso que deixasse de achar os scripts de uma origem passaria calado.
    # Quem retira um script de propósito baixa o piso dela.
    expect(reading.read[:js_erb]).to be >= 10
    expect(reading.read[:tag]).to be >= 40
    expect(reading.read[:ruby]).to be >= 3
  end

  # As respostas das gems rodam na mesma página. O piso é por origem, como acima.
  {
    "active_scaffold" => { js_erb: 15, tag: 1, ruby: 1 },
    "recordselect" => { js_erb: 1, tag: 1, ruby: 1 },
    "active_scaffold_duplicate" => { js_erb: 1 },
  }.each do |gem, floor|
    it "nenhum script da gem #{gem} tem" do
      spec = Gem.loaded_specs.fetch(gem)
      reading = scan(spec.full_gem_path)
      message = advice(reading, gem: "#{gem} #{spec.version}")

      expect(message).to be_empty, message
      expect(reading.read).to include(floor.transform_values { |least| be >= least })
    end
  end

  describe "a mensagem da falha" do
    it "diz o conserto da declaração solta" do
      expect(advice(Reading.new(["a.js.erb:2: let"], [], {}))).to match(/redeclaração\. Ponha o corpo.*bloco \{ \}:\na\.js\.erb:2: let\z/)
    end

    it "diz, do script que não se leu, onde está e o que não se entendeu, sem o conserto da declaração" do
      message = advice(Reading.new([], ["a.js.erb:2: { sem par"], {}))

      expect(message).to match(/não entendeu.*ensine a forma.*:\na\.js\.erb:2: \{ sem par\z/)
      expect(message).not_to include("bloco { }")
    end

    it "diz que o script é da gem, com a versão" do
      message = advice(Reading.new(["app/views/a.js.erb:2: let"], ["lib/b.rb:3: { sem par"], {}), gem: "x 1.2")

      expect(message).to include("O script é da gem x 1.2, e não se edita aqui", "Ele é da gem x 1.2: leia-o")
      expect(message).not_to include("Ponha o corpo", "Escreva-o")
    end
  end

  describe "o analisador" do
    def loose(source, path = "resposta.js.erb")
      TopLevelJs.declarations(path, source).map { |found| [found.line, found.keyword] }
    end

    {
      "let" => "$('#a').show()\nlet config = 1;",
      "const" => "$('#a').show()\nconst config = 1;",
      "class" => "$('#a').show()\nclass Config { }",
      "let que desmonta objeto" => "\nlet { a } = b;",
      "let depois de bloco fechado" => "{ let a = 1 }\nlet b = 2;",
      "let depois de template literal" => "$(`#${ { a: 1 }.a } }`)\nlet b = 2;",
      "let depois de regex com chave e aspas" => "x = /[/{\"]/\nlet b = 2;",
      "let depois de divisao" => "x = a / 2; y = b / 2\nlet b = 2;",
      "let depois de i++ dividido" => "\na = i++ / 2; let b = 1; c = 4 / 2;",
      "let depois da regex que segue o if" => "if (a) /{/.test(b)\nlet c = 1;",
      "let com comentario antes do nome" => "\nlet /* a */ b = 1;",
      "let depois de tag do ERB com chave" => "<% itens.each { |i| %>\nlet b = 2; <% } %>",
      "let no ramo do else" => "<% if a %>f()<% else %>\nlet b = 2;<% end %>",
      "let num ramo de dentro do else" => "<% if a %>f()<% else %><% if b %>\nlet c = 1;<% else %>g()<% end %><% end %>",
      "let de nome escrito pelo ERB" => "\nlet <%= nome %> = 2;",
    }.each do |label, source|
      it "acusa, com a linha: #{label}" do
        expect(loose(source)).to eq([[2, source.lines.last[/let|const|class/]]])
      end
    end

    {
      "em funcao" => "function f() { let a = 1; const b = 2; class C {} }",
      "em funcao chamada na hora" => "(function() {\n  let a = 1;\n})();",
      "em arrow function" => "$(() => {\n  const a = 1;\n});",
      "em bloco" => "{\n  let a = 1;\n}",
      "no for" => "for (let i = 0; i < 2; i++) { }",
      "em string" => "a = 'let b = 1'; c = \"{\"; d = 'it\\'s; const e';",
      "em template literal" => "a = `\nlet b = ${c} const d\n`;",
      "em comentario" => "// let a = 1\n/* const b = 2\nclass C */",
      "em tag do ERB" => "<% let = 1 %>\n<%# const a = 1\n let b %><%= const %>",
      "como propriedade" => "a.let; a.class; b = { class: 'c' };",
      "class como valor" => "a = class B { };",
      "class como valor de arrow function" => "a = () => class B { };",
      "var, que pode repetir" => "var a = 1;",
      "depois da regex com aspas que segue o if" => "if (a) /['\"]/.test(b);",
      "com a chave aberta nos dois ramos do if" => "<% if a %>if (b) {<% else %>if (c) {<% end %> let d = 1; }",
      "com a chave aberta em cada ramo do elsif" =>
        "<% if a %>if (b) {<% elsif c %>if (d) {<% else %>{<% end %> let e = 1; }",
      "com a chave aberta nos dois ramos do unless" => "<% unless a %>if (b) {<% else %>{<% end %> let c = 1; }",
      "com a chave aberta em cada ramo do case" =>
        "<% case a %><% when 1 %>if (b) {<% when 2 %>if (c) {<% else %>{<% end %> let d = 1; }",
    }.each do |label, source|
      it "não acusa: #{label}" do
        expect(loose(source)).to eq([])
      end
    end

    it "lê, na view, só o que está em <script> e no javascript_tag" do
      view = <<~ERB
        let fora = 1
        <script type="text/javascript">
          let a = "<%= b > c %>";
        </script>
        <%= javascript_tag nonce: true do %>
          <% if g %> h() <% end %>
          const d = 1;
        <% end %>
        <script type="text/x-template">let e = 1</script>
        <script type="module">let f = 1</script>
      ERB

      expect(loose(view, "_campo.html.erb")).to eq([[3, "let"], [7, "const"]])
    end

    it "lê o <script> que o helper escreve" do
      helper = <<~'RUBY'
        # comentário com <script> let a = 1 </script>
        "<script>
          f(#{itens.map { |i| "{#{i}" }.join});
          let b = #{valor.to_json};
        </script>"
      RUBY

      expect(loose(helper, "campo_helper.rb")).to eq([[4, "let"]])
    end

    {
      "de tipo vazio" => ["<script type=\"\">\nlet a = 1\n</script>", "let"],
      "com atributo data-type" => ["<script data-type=\"x\">\nlet a = 1\n</script>", "let"],
      "com espaço no fechamento" => ["<script>\nlet a = 1\n</script >", "let"],
      "no javascript_tag que recebe o texto" => ["\n<%= javascript_tag \"let a = 1\" %>", "let"],
      "no javascript_tag com if atribuído" =>
        ["<%= javascript_tag do %><% x = if g %>h()<% end %>\nconst a = 1\n<% end %>", "const"],
      "no javascript_tag com if de uma tag só" =>
        ["<%= javascript_tag do %><% if a then b end %>\nconst a = 1\n<% end %>", "const"],
    }.each do |label, (view, keyword)|
      it "acusa, na view, o script #{label}" do
        expect(loose(view, "_campo.html.erb")).to eq([[2, keyword]])
      end
    end

    {
      "em comentário do HTML" => "<!-- <script>let a = 1</script> -->",
      "no javascript_tag de módulo" => "<%= javascript_tag type: \"module\" do %>let a = 1<% end %>",
      "depois do javascript_tag" => "<%= javascript_tag do %><% if a then b end %>f()<% end %> let c = 1",
    }.each do |label, view|
      it "não acusa, na view, o que está #{label}" do
        expect(loose(view, "_campo.html.erb")).to eq([])
      end
    end

    {
      "com a quebra de linha escrita" => 'x = "<script>// f\nlet a = 1</script>"',
      "somado a outro texto" => 'x = b + "<script>f(" + c + "); let a = 1</script>"',
      "no javascript_tag" => 'javascript_tag("let a = #{b.to_json}", nonce: true)',
      "no bloco do javascript_tag" => 'javascript_tag { "let a = 1".html_safe }',
      "no content_tag" => 'content_tag(:script, "let a = 1")',
      "no render js:" => 'render js: "let a = 1"',
      "no heredoc" => "javascript_tag <<~JS\n  let a = 1\nJS",
    }.each do |label, helper|
      it "acusa, no Ruby, o script #{label}" do
        expect(loose(helper, "campo_helper.rb")).to eq([[helper.include?("<<~") ? 2 : 1, "let"]])
      end
    end

    it "não toma por aspa solta a aspa escapada do Ruby" do
      helper = <<~'RUBY'
        "<script>f(\"a\", 'it\\'s')</script>"
      RUBY

      expect(loose(helper, "campo_helper.rb")).to eq([])
    end

    {
      "chave sem par" => ["a()\nf(function() {\nlet a = 1;", "resposta.js.erb", 2],
      "aspas sem par" => ["a()\na = 'b\nlet c = 1;", "resposta.js.erb", 2],
      "<script> sem fechamento" => ["\n<script>let a = 1", "_campo.html.erb", 2],
      "tipo que só se sabe ao rodar" => ["\n<script type=\"<%= t %>\">let a = 1</script>", "_campo.html.erb", 2],
      "javascript_tag com o script em variável" => ["\n<%= javascript_tag codigo %>", "_campo.html.erb", 2],
      "render js: com o script em variável" => ["\nrender js: codigo", "campo_controller.rb", 2],
      "<script> aberto num texto e fechado noutro" => ["\nx << \"<script>let a = 1\"\nx << \"</script>\"", "campo_helper.rb", 2],
      "Ruby inválido" => ["\n<%= f( %> let a = 1", "resposta.js.erb", 2],
    }.each do |label, (source, path, line)|
      it "diz que não leu, com a linha: #{label}" do
        expect { loose(source, path) }.to raise_error(TopLevelJs::Illegible) { |error| expect(error.line).to eq(line) }
      end
    end
  end
end
