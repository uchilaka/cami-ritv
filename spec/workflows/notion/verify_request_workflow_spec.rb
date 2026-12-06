# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Notion::VerifyRequestWorkflow do
  subject(:result) { described_class.call(webhook:, signature_header:, body:) }

  let(:webhook) { Fabricate.build(:notion_webhook) }
  # Deliberately not the output of JSON.generate: key order and spacing as Notion might send
  # them, so only an HMAC over the raw bytes can match.
  let(:body) { '{"type": "page.properties_updated", "id":"b617e9d0-7267-4a7b-a62f-8635c4d0f6cd"}' }
  # Computed here rather than through described_class.expected_signature, so a regression in
  # that method cannot make the spec agree with it.
  let(:valid_signature) { "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', webhook.verification_token, body)}" }
  let(:signature_header) { valid_signature }

  before do
    allow(Notion::Utils).to receive(:skip_signature_validation?).and_return(false)
  end

  context 'when the signature is the HMAC of the raw request body' do
    it { is_expected.to be_success }
  end

  context 'when the header arrives as ASCII-8BIT, as Rack hands it over' do
    let(:signature_header) { valid_signature.dup.force_encoding(Encoding::ASCII_8BIT) }

    it { is_expected.to be_success }
  end

  context 'when the body was changed after signing' do
    let(:signature_header) do
      "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', webhook.verification_token, "#{body} ")}"
    end

    it { is_expected.to be_failure }
  end

  context 'when the signature was made with a different token' do
    let(:signature_header) { "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', 'not-the-token', body)}" }

    it { is_expected.to be_failure }
  end

  context 'when the signature header is missing' do
    let(:signature_header) { nil }

    it { is_expected.to be_failure }
  end

  context 'when the webhook has no verification token yet' do
    let(:webhook) { Fabricate.build(:notion_webhook, verification_token: nil) }
    let(:signature_header) { "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', '', body)}" }

    it { is_expected.to be_failure }
  end

  context 'when there is no webhook' do
    let(:webhook) { nil }
    let(:signature_header) { 'sha256=anything' }

    it { is_expected.to be_failure }
  end

  context 'when signature validation is switched off by feature flag' do
    let(:signature_header) { nil }

    before do
      allow(Notion::Utils).to receive(:skip_signature_validation?).and_return(true)
    end

    it { is_expected.to be_success }
  end
end
