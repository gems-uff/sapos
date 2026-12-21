# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "rails_helper"

# Os inputs de interface dos campos compostos trazem o endereço de quem se
# candidata. Eles não podem ir para a URL do redirect, que fica em log.
RSpec.describe "Redirect do update da candidatura", type: :request do
  before(:each) do
    administrador = create_confirmed_user(
      [FactoryBot.create(:role_administrador)],
      "adm@redirect.test", "Administrador", "A1b2c3d4!"
    )
    sign_in administrador
  end

  let(:application) { FactoryBot.create(:admission_application) }

  def update_application(extra = {})
    put admission_application_path(application, override: true),
      params: { record: { override: "1" } }.merge(extra)
  end

  it "volta para a lista" do
    update_application
    expect(response).to redirect_to(admission_applications_path)
  end

  it "não leva os campos de interface para a URL" do
    update_application(city: "X", state: "Y", country: "Z")
    expect(response).to redirect_to(admission_applications_path)
  end
end
