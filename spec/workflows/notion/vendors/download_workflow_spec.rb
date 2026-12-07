# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Notion::Vendors::DownloadWorkflow, type: :workflow do
  let(:remote_record_id) { SecureRandom.uuid }
  let(:vendor_name) { 'Acme Supplies LLC' }
  let(:vendor_email) { "billing+#{SecureRandom.hex(4)}@acme.example" }
  let(:page_url) { 'https://www.notion.so/Acme-Supplies-LLC-24a31362306980089254ce1db0e13474' }
  let(:vendor_database_id) { SecureRandom.uuid }
  let!(:webhook) { Fabricate(:notion_webhook, data: { vendor_database_id: }) }
  # Notion returns the parent id without dashes in some payloads; the check
  # must not depend on the format.
  let(:page_database_id) { vendor_database_id.delete('-') }
  # Property names are deliberately not "Name"/"Email": the workflow finds the
  # title and email properties by their Notion type, not by column name.
  let(:record_data) do
    {
      'object' => 'page',
      'id' => remote_record_id,
      'url' => page_url,
      'parent' => { 'type' => 'database_id', 'database_id' => page_database_id },
      'created_time' => '2025-08-09T17:52:00.000Z',
      'last_edited_time' => '2025-08-25T00:37:00.000Z',
      'properties' => {
        'Vendor' => {
          'id' => 'title', 'type' => 'title',
          'title' => [{ 'type' => 'text', 'text' => { 'content' => vendor_name }, 'plain_text' => vendor_name }],
        },
        'Billing email' => { 'id' => '%60oJN', 'type' => 'email', 'email' => vendor_email },
        'Notes' => { 'id' => 'LcT%7D', 'type' => 'rich_text', 'rich_text' => [] },
      },
    }
  end
  let(:source_event) { nil }
  let(:client) { instance_double(Notion::Client) }

  subject(:result) { described_class.call(remote_record_id:, source_event:) }

  before do
    allow(Notion::Client).to receive(:new).and_return(client)
    allow(client).to receive(:get_entity).with(id: remote_record_id, type: 'page').and_return(record_data)
  end

  context 'when no vendor is linked to the Notion page yet' do
    it { is_expected.to be_a_success }

    it 'creates a vendor' do
      expect { result }.to change(Vendor, :count).by(1)
    end

    it 'maps the title and email properties by type' do
      expect(result.record).to have_attributes(display_name: vendor_name, email: vendor_email, type: 'Vendor')
    end

    it 'links the vendor back to the Notion page' do
      expect(result.record.metadata).to include('notion_page_id' => remote_record_id, 'notion_url' => page_url)
    end

    it 'keeps the default contacts list in metadata' do
      expect(result.record.metadata).to include('contacts' => [])
    end
  end

  context 'when a vendor is already linked to the Notion page' do
    let!(:existing_vendor) do
      Fabricate(:vendor, display_name: 'Old name', email: nil,
                         metadata: { 'contacts' => [], 'notion_page_id' => remote_record_id })
    end

    it 'updates it instead of creating another' do
      expect { result }.not_to change(Vendor, :count)
    end

    it 'applies the Notion values' do
      result
      expect(existing_vendor.reload).to have_attributes(display_name: vendor_name, email: vendor_email)
    end
  end

  context 'when the Notion email property is blank' do
    before { record_data['properties']['Billing email']['email'] = nil }

    it { is_expected.to be_a_success }
    it { expect(result.record.email).to be_nil }

    context 'and the linked vendor already has an email' do
      let!(:existing_vendor) do
        Fabricate(:vendor, email: 'kept@acme.example',
                           metadata: { 'contacts' => [], 'notion_page_id' => remote_record_id })
      end

      it 'keeps it' do
        result
        expect(existing_vendor.reload.email).to eq('kept@acme.example')
      end
    end
  end

  context 'when a source event is given' do
    let(:source_event) { Fabricate(:vendor_created_event, integration: :notion) }

    it 'marks it completed on success' do
      result
      expect(source_event.reload).to be_completed
    end

    context 'and the upsert fails' do
      before { record_data['properties']['Vendor']['title'] = [] }

      it 'marks it failed' do
        result
        expect(source_event.reload).to be_failed
      end
    end
  end

  shared_examples 'a failed vendor upsert' do
    it { is_expected.to be_a_failure }

    it 'creates no vendor' do
      expect { result }.not_to change(Vendor, :count)
    end

    it 'logs an error' do
      allow(Rails.logger).to receive(:error)
      result
      expect(Rails.logger).to have_received(:error).with(%r{Vendor upsert from Notion page}, any_args)
    end
  end

  context 'when the page has no title' do
    before { record_data['properties']['Vendor']['title'] = [] }

    it_behaves_like 'a failed vendor upsert'
  end

  context 'when the email already belongs to another account' do
    before { Fabricate(:vendor, email: vendor_email) }

    it_behaves_like 'a failed vendor upsert'
  end

  context 'when the Notion client returns no data' do
    let(:record_data) { nil }

    it_behaves_like 'a failed vendor upsert'
  end

  context 'when the Notion client raises' do
    before { allow(client).to receive(:get_entity).and_raise(StandardError, 'Notion is down') }

    it_behaves_like 'a failed vendor upsert'
    it { expect(result.message).to eq('Notion is down') }
  end

  context 'when the page is not in the vendor database' do
    let(:page_database_id) { SecureRandom.uuid }

    it_behaves_like 'a failed vendor upsert'
    it { expect(result.message).to eq('Notion page is not in the vendor database') }
  end

  context 'when no vendor database is configured' do
    let!(:webhook) { Fabricate(:notion_webhook) }

    it_behaves_like 'a failed vendor upsert'
  end

  context 'when the source event belongs to a webhook' do
    let(:other_database_id) { SecureRandom.uuid }
    let(:source_event) do
      Fabricate(:vendor_created_event, integration: :notion,
                                       eventable: Fabricate(:webhook, data: { vendor_database_id: other_database_id }))
    end

    it 'checks the page against that webhook' do
      expect(result).to be_a_failure
    end

    context 'whose vendor database holds the page' do
      let(:page_database_id) { other_database_id }

      it { is_expected.to be_a_success }
    end
  end

  context 'when the remote record id is not a Notion id' do
    let(:remote_record_id) { '../users/me' }

    it_behaves_like 'a failed vendor upsert'
    it { expect(result.message).to eq('Invalid Notion page id') }

    it 'never calls the Notion API' do
      result
      expect(client).not_to have_received(:get_entity)
    end

    # The id is unverified webhook input of any length, so it stays out of the log.
    it 'leaves the invalid id out of the error log' do
      allow(Rails.logger).to receive(:error)
      result
      expect(Rails.logger).not_to have_received(:error).with(a_string_including(remote_record_id), any_args)
    end
  end
end
