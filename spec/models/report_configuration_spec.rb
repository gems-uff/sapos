# Copyright (c) Universidade Federal Fluminense (UFF).
# This file is part of SAPOS. Please, consult the license terms in the LICENSE file.

# frozen_string_literal: true

require "spec_helper"

RSpec.describe ReportConfiguration, type: :model do
  let(:query) do
    ReportConfiguration.new(
      text: "config",
      order: 1,
      x: 100,
      y: 200,
      scale: 1
    )
  end
  subject { query }
  context "Validations" do
    it { should be_valid }
    it { should validate_presence_of(:text) }
    it { should validate_presence_of(:order) }
    it { should validate_presence_of(:x) }
    it { should validate_presence_of(:y) }
    it { should validate_presence_of(:scale) }
    it { should validate_numericality_of(:expiration_in_months).only_integer.is_greater_than(0).allow_nil }
    it "expiration_in_months_only_for_qr_code" do
      query.signature_type = "manual"
      query.expiration_in_months = 1
      query.valid?
      expect(query.errors[:expiration_in_months]).to include(I18n.t("activerecord.errors.models.report_configuration.attributes.expiration_in_months.only_for_qr_code"))
    end

    describe "image size" do
      before(:each) do
        query.image = Rack::Test::UploadedFile.new(
          Rails.root.join("spec/fixtures/user.png"), "image/png"
        )
      end

      def stub_image_size(bytes)
        allow(query.image).to receive(:file).and_return(double(size: bytes))
      end

      it "is valid when the image is within the limit" do
        stub_image_size(14.megabytes)
        expect(query).to be_valid
      end

      it "is invalid when the image exceeds the limit" do
        stub_image_size(16.megabytes)
        expect(query).to have_error(:file_too_large).on(:image).with_parameters(count: 15)
      end

      context "when the stored image is above the limit" do
        # A imagem nao tinha limite antes, e a coluna guarda ate 16 MiB: pode
        # haver imagem gravada acima de 15 MB. O tamanho gravado e o da linha em
        # carrier_wave_files, que se infla aqui para nao gravar 16 MB.
        let(:stored) do
          query.save!
          CarrierWave::Storage::ActiveRecord::ActiveRecordFile
            .find_by(medium_hash: query.image_identifier)
            .update_column(:size, 16.megabytes)
          ReportConfiguration.find(query.id)
        end

        it "does not measure the stored image again" do
          expect(stored).to be_valid
        end

        it "lets the image be removed" do
          stored.remove_image = "1"

          expect(stored).to be_valid
          # Remover so desliga o arquivo do registro: a linha fica.
          expect { stored.save! }.not_to change(CarrierWave::Storage::ActiveRecord::ActiveRecordFile, :count)
          expect(ReportConfiguration.find(stored.id).image).to be_blank
        end
      end

      # Duplicar copia os bytes da imagem gravada como envio novo, e eles sao
      # medidos. A copia e recusada, e o motivo aparece na imagem: quem duplica
      # troca o logo e duplica de novo.
      it "refuses a duplicate of a stored image above the limit and says why" do
        # O limite baixa para 1 MB so aqui: gravar uma imagem acima de 15 MB
        # de verdade nao passa no MariaDB do CI, em que o INSERT manda o
        # binario em hexadecimal (o dobro dos bytes) e estoura o
        # max_allowed_packet padrao, de 16 MiB.
        stub_const("ReportConfiguration::MAX_IMAGE_SIZE_MB", 1)
        tmp = Tempfile.new(["logo", ".png"])
        tmp.binmode
        tmp.write("0" * 2.megabytes)
        tmp.rewind
        query.image = Rack::Test::UploadedFile.new(tmp.path, "image/png")
        query.save!(validate: false)

        copia = ReportConfiguration.find(query.id).dup

        expect(copia).to have_error(:file_too_large).on(:image).with_parameters(count: 1)
      end
    end
  end
end
