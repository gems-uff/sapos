# frozen_string_literal: true

class Users::SessionsController < Devise::SessionsController
  # O Warden testa o cookie de "Lembrar de mim" antes da senha, e o de conta
  # bloqueada interrompe a autenticação. Precisa rodar antes do
  # require_no_authentication, que já aciona o cookie.
  prepend_before_action :discard_locked_remember_cookie, only: :create

  # before_action :configure_sign_in_params, only: [:create]

  # GET /resource/sign_in
  # def new
  #   super
  # end

  # POST /resource/sign_in
  # def create
  #   super
  # end

  # DELETE /resource/sign_out
  # def destroy
  #   super
  # end

  # protected

  # If you have extra params to permit, append them to the sanitizer.
  # def configure_sign_in_params
  #   devise_parameter_sanitizer.permit(:sign_in, keys: [:attribute])
  # end

  private
    def discard_locked_remember_cookie
      key = User.rememberable_options.fetch(:key, "remember_user_token")
      cookie = cookies.signed[key]
      return unless cookie && User.serialize_from_cookie(*cookie)&.access_locked?

      cookies.delete(key, Devise::Controllers::Rememberable.cookie_values.merge(User.rememberable_options))
    end
end
