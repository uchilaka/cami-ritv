# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Webhooks::Records', type: :request do
  let(:admin_user) { Fabricate(:admin) }
  let(:webhook) do
    Fabricate(
      :notion_webhook,
      data: {
        integration_id: SecureRandom.uuid,
        integration_name: 'Notion Integration',
        records_index_workflow_name: Notion::Deals::DownloadLatestWorkflow.name,
        record_download_workflow_name: Notion::Deals::DownloadWorkflow.name,
      }
    )
  end
  let(:deal) do
    Struct::Deal.new(
      integration: :notion,
      remote_system_id: 'notion-page-123',
      name: 'Acme expansion',
      email: 'buyer@example.com',
      deal_stage: 'New',
      deal_value: 1200,
      created_at: Time.zone.parse('2026-11-01 10:00'),
      updated_at: Time.zone.parse('2026-11-02 10:00')
    )
  end
  let(:modal_frame_id) { 'webhook-record-modal' }

  before { sign_in admin_user }

  describe 'GET /webhooks/:webhook_id/records' do
    before do
      allow(Notion::Deals::DownloadLatestWorkflow)
        .to receive(:call).and_return(Interactor::Context.new(records: [deal]))
    end

    it 'targets the record modal frame from each "View" link' do
      get webhook_records_path(webhook)

      page = Nokogiri::HTML(response.body)
      view_link = page.at_css("a[href*='#{deal.remote_system_id}']")
      expect(view_link['data-turbo-frame']).to eq(modal_frame_id)
    end

    it 'renders an empty frame for the record modal to load into' do
      get webhook_records_path(webhook)

      frame = Nokogiri::HTML(response.body).at_css("turbo-frame##{modal_frame_id}")
      expect(frame).to be_present
      expect(frame.element_children).to be_empty
    end
  end

  describe 'GET /webhooks/:webhook_id/records/:id' do
    before do
      allow(Notion::Deals::DownloadWorkflow)
        .to receive(:call).and_return(Interactor::Context.new(record: deal))
    end

    context 'when requested from the record modal frame' do
      before do
        get webhook_record_path(webhook, deal.remote_system_id),
            headers: { 'Turbo-Frame' => modal_frame_id }
      end

      let(:frame) { Nokogiri::HTML(response.body).at_css("turbo-frame##{modal_frame_id}") }

      it { expect(response).to be_successful }

      it 'wraps the record in a modal that resets its frame when hidden' do
        modal = frame.at_css('.flowbite-modal')
        expect(modal['data-modal-reset-frame']).to eq('true')
        expect(modal.text).to include('Acme expansion')
      end

      it 'gives the modal a client-side close button' do
        expect(frame.at_css('.flowbite-modal button[data-modal-dismiss]')).to be_present
      end

      it 'links to the full record page outside the frame' do
        full_page_link = frame.at_css("a[data-turbo-frame='_top']")
        expect(full_page_link['href']).to end_with(webhook_record_path(webhook, deal.remote_system_id))
      end
    end

    context 'when requested as a full page' do
      before { get webhook_record_path(webhook, deal.remote_system_id) }

      it 'renders the record page without the modal' do
        expect(response).to be_successful
        expect(response.body).to include('Deal: Acme expansion')
        expect(response.body).not_to include('flowbite-modal')
      end

      it 'does not persist the fetch notice for the next request' do
        # A rendered (not redirected) notice must be flash.now: anything left in
        # the session flash shows up on whatever page loads next.
        expect(session['flash']&.dig('flashes', 'success')).to be_nil
      end
    end
  end
end
