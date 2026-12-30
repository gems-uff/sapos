# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# A resposta em JavaScript e o <script> que chega por AJAX rodam no escopo
# global da página. Um `let`, `const` ou `class` solto ali vira declaração
# global, e a segunda resposta igual falha inteira, por redeclaração: a tela
# funciona no primeiro clique e para no segundo.
RSpec.describe "Declaracao solta nos scripts das views" do
  def self.erb_files(dir) = Dir[File.join(dir, "**/*.erb")].sort

  # As linhas com declaração solta, e quantos scripts foram lidos.
  def scan(files, root)
    loose = []
    scripts = 0
    files.each do |file|
      source = File.read(file)
      name = file.delete_prefix("#{root}/")
      scripts += TopLevelJs.scripts(name, source).size
      TopLevelJs.declarations(name, source).each { |found| loose << "#{name}:#{found.line}: #{found.keyword}" }
    rescue TopLevelJs::Illegible => error
      loose << "#{name}: o analisador não leu o script (#{error.message})"
    end
    [loose, scripts]
  end

  def advice(loose)
    "Declaração no nível superior do script, que vira global e derruba a segunda " \
    "resposta da mesma página por redeclaração. Ponha o corpo do script num bloco { }:\n" + loose.join("\n")
  end

  it "nenhuma view nem helper do SAPOS tem" do
    files = self.class.erb_files(Rails.root.join("app/views").to_s) + Dir[Rails.root.join("{app,lib}/**/*.rb").to_s].sort
    loose, scripts = scan(files, Rails.root.to_s)

    # O percurso que deixasse de achar os scripts passaria calado.
    expect(files.count { |file| file.end_with?(".js.erb") }).to be >= 10
    expect(scripts).to be >= 50
    expect(loose).to be_empty, advice(loose)
  end

  # As respostas das gems rodam na mesma página.
  %w[active_scaffold recordselect active_scaffold_duplicate].each do |gem|
    it "nenhuma view da gem #{gem} tem" do
      root = Gem.loaded_specs.fetch(gem).full_gem_path
      files = self.class.erb_files(File.join(root, "app/views"))
      loose, scripts = scan(files, root)

      expect(scripts).to be > 0
      expect(loose).to be_empty, advice(loose)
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
      "let depois de tag do ERB com chave" => "<% itens.each { |i| %>\nlet b = 2;",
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
      "var, que pode repetir" => "var a = 1;",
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

    it "não dá por limpo o que não consegue ler" do
      expect { loose("f(function() {\nlet a = 1;") }.to raise_error(TopLevelJs::Illegible, /sem par.*linha 1/)
      expect { loose("a = 'b\nlet c = 1;") }.to raise_error(TopLevelJs::Illegible, /aspas sem par/)
    end
  end
end
