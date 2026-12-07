# frozen_string_literal: true

require 'rails_helper'

RSpec.describe Notion::FetchVendorJob, type: :job do
  let(:remote_record_id) { SecureRandom.uuid }
  let(:source_event) { Fabricate(:vendor_created_event, integration: :notion) }

  before { allow(Notion::Vendors::DownloadWorkflow).to receive(:call) }

  it 'runs the download workflow with the source event' do
    described_class.perform_now(remote_record_id:, source_event_id: source_event.id)
    expect(Notion::Vendors::DownloadWorkflow)
      .to have_received(:call).with(remote_record_id:, source_event:)
  end

  it 'runs without a source event' do
    described_class.perform_now(remote_record_id:)
    expect(Notion::Vendors::DownloadWorkflow)
      .to have_received(:call).with(remote_record_id:, source_event: nil)
  end
end
