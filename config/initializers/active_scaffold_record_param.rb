# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

# A edicao e a criacao do active_scaffold leem os campos do formulario em
# params[:record] sem conferir se vieram. O envio sem o conjunto record, ou com
# texto no lugar dele, para num NoMethodError dentro da gem, e com lista, num
# TypeError: erro 500 para quem envia e e-mail de erro para os mantenedores.
#
# Aqui ele responde 400, sem corpo e sem e-mail, e nada e gravado. A resposta
# sai do controller porque o 400 que o Rails da a excecao que escapa passa
# antes pelo exception_notification, que nao ignora ParameterMissing. No
# formulario enviado por JavaScript, a gem mostra a mensagem de erro dela. Sem
# e-mail, o rastro da recusa e o aviso no log, com o controller, a acao e o
# motivo; os parametros ficam fora dele, porque podem ter dado pessoal.
#
# A conferencia e no update_save e no do_create, e nao num before_action: ali
# quem nao pode alterar o registro ja foi recusado, e continua recebendo a
# recusa, e nao o 400. Quem trata a falta do record no proprio controller, como
# a edicao da candidatura (do_update), poe um conjunto vazio no lugar, que
# passa. O update_save com no_record_param_update nao le o record e tambem
# passa.
#
# Ao atualizar a gem, confira se a edicao ainda grava pelo update_save, com
# attributes e no_record_param_update, e a criacao pelo do_create, com
# options[:attributes]; e se nenhuma outra acao passou a chama-los fora de
# update e create, onde a excecao nao seria resgatada.
# spec/requests/scaffold_record_param_spec.rb percorre os scaffolds.
#
# Prepend nos modulos, porque sao incluidos em cada controller pela chamada
# active_scaffold e ficariam na frente de um metodo do ApplicationController.
# update e create sao acoes tambem na gem; o resto e protected como nela.
module ActiveScaffoldRecordParam
  class Missing < ActionController::BadRequest; end

  protected
    def require_record_param(attributes)
      raise Missing, "record ausente ou fora do formato" unless params_hash?(attributes)
    end

    def refuse_missing_record(error)
      logger.warn("Envio recusado com 400 em #{controller_path}##{action_name}: #{error.message}")
      head :bad_request
    end
end

module ActiveScaffoldRecordParamUpdate
  include ActiveScaffoldRecordParam

  def update
    super
  rescue ActiveScaffoldRecordParam::Missing => error
    refuse_missing_record(error)
  end

  protected
    def update_save(**options)
      require_record_param(options.fetch(:attributes) { params[:record] }) unless options[:no_record_param_update]
      super
    end
end

module ActiveScaffoldRecordParamCreate
  include ActiveScaffoldRecordParam

  def create
    super
  rescue ActiveScaffoldRecordParam::Missing => error
    refuse_missing_record(error)
  end

  protected
    def do_create(options = {})
      require_record_param(options[:attributes] || params[:record])
      super
    end
end

ActiveScaffold::Actions::Update.prepend(ActiveScaffoldRecordParamUpdate)
ActiveScaffold::Actions::Create.prepend(ActiveScaffoldRecordParamCreate)
