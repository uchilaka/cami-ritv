# frozen_string_literal: true

require 'rails_helper'

# Exercises the real X-Notion-Signature check end to end. events_spec.rb stubs
# ActiveSupport::SecurityUtils.secure_compare and the skip flag for its documentation
# examples, so it cannot catch a signature regression; this file stubs neither.
RSpec.describe 'Notion webhook signature verification', type: :request do
  let(:path) { '/api/v2/webhooks/notion/events' }
  let(:database_id) { SecureRandom.uuid }
  let(:integration_id) { SecureRandom.uuid }
  let!(:webhook) do
    Fabricate(:notion_webhook, data: { integration_id:, integration_name: 'CAMI Lab Integration',
                                       vendor_database_id: database_id, })
  end
  let(:raw_body) do
    {
      'id' => 'b617e9d0-7267-4a7b-a62f-8635c4d0f6cd',
      'timestamp' => '2025-08-09T10:20:53.273Z',
      'workspace_id' => '0c39cfc7-e1df-41ee-90d8-9147e025de23',
      'workspace_name' => 'Test Workspace',
      'subscription_id' => '210d872b-594c-8112-adcf-00998896998d',
      'integration_id' => integration_id,
      'authors' => [{ 'id' => '65a600e7-9de7-4bff-b158-07c1d4b1dc71', 'type' => 'person' }],
      'attempt_number' => 1,
      'entity' => { 'id' => '22631362-3069-80c5-bd8e-f024ef3c6fcd', 'type' => 'page' },
      'type' => 'page.properties_updated',
      'data' => { 'parent' => { 'id' => database_id, 'type' => 'database' } },
    }.to_json
  end
  let(:valid_signature) { "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', webhook.verification_token, raw_body)}" }

  def post_event(body, signature: nil)
    headers = { 'CONTENT_TYPE' => 'application/json' }
    headers['X-Notion-Signature'] = signature if signature
    post path, params: body, headers:
  end

  before do
    allow(Notion::Utils).to receive(:skip_signature_validation?).and_return(false)
    Flipper.enable(:feat__notion_use_persist_event_workflow)
  end

  after do
    Flipper.disable(:feat__notion_use_persist_event_workflow)
  end

  context 'when an event carries a valid signature' do
    it 'accepts it' do
      post_event(raw_body, signature: valid_signature)

      expect(response).to have_http_status(:ok)
    end
  end

  context 'when an event carries a signature for a different body' do
    it 'rejects it as unauthorized' do
      forged = "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', webhook.verification_token, '{}')}"
      post_event(raw_body, signature: forged)

      expect(response).to have_http_status(:unauthorized)
    end
  end

  context 'when an event has no signature header' do
    it 'rejects it as unauthorized' do
      post_event(raw_body)

      expect(response).to have_http_status(:unauthorized)
    end
  end

  # config/environments/test.rb turns forgery protection off; every deployed environment has
  # it on, and a webhook never carries a CSRF token.
  context 'when forgery protection is on, as in production' do
    around do |example|
      original = ActionController::Base.allow_forgery_protection
      ActionController::Base.allow_forgery_protection = true
      example.run
    ensure
      ActionController::Base.allow_forgery_protection = original
    end

    it 'accepts a validly signed event without a CSRF token' do
      post_event(raw_body, signature: valid_signature)

      expect(response).to have_http_status(:ok)
    end

    it 'rejects an unsigned event as unauthorized' do
      post_event(raw_body)

      expect(response).to have_http_status(:unauthorized)
    end
  end

  context 'when Notion sends the one-time verification_token handshake' do
    # Notion cannot sign this request: the token it would sign with is what it delivers.
    it 'accepts it unsigned and stores the token' do
      post_event({ verification_token: 'fresh-token-from-notion' }.to_json)

      expect(response).to have_http_status(:ok)
      expect(webhook.reload.verification_token).to eq('fresh-token-from-notion')
    end
  end
end
