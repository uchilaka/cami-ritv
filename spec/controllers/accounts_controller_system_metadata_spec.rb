# frozen_string_literal: true

require 'rails_helper'

# The create and update request specs are disabled (xdescribe), so the
# metadata stripping is pinned at the params level instead.
RSpec.describe AccountsController, type: :controller do
  describe '#strip_system_metadata' do
    let(:account_params) do
      ActionController::Parameters.new(
        display_name: 'Acme',
        metadata: { 'notion_page_id' => SecureRandom.uuid, 'notion_url' => 'https://www.notion.so/x', 'echo' => 'ack' }
      ).permit(:display_name, metadata: {})
    end

    before { controller.send(:strip_system_metadata, account_params) }

    it 'removes the keys the Notion vendor sync owns' do
      expect(account_params[:metadata].to_h).not_to include('notion_page_id', 'notion_url')
    end

    it 'keeps the rest of the metadata' do
      expect(account_params[:metadata].to_h).to eq('echo' => 'ack')
    end

    it 'ignores params with no metadata' do
      expect { controller.send(:strip_system_metadata, nil) }.not_to raise_error
    end
  end
end
