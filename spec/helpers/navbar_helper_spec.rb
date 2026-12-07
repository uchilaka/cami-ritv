# frozen_string_literal: true

require 'rails_helper'

RSpec.describe NavbarHelper, type: :helper do
  describe '#ngrok_proxy_in_use?' do
    it 'is true when the request arrives through an ngrok domain' do
      helper.request.host = 'accounts.larcity.ngrok.dev'

      expect(helper.ngrok_proxy_in_use?).to be(true)
    end

    it 'is false on localhost' do
      helper.request.host = 'localhost'

      expect(helper.ngrok_proxy_in_use?).to be(false)
    end

    it 'is false for a host that only contains an ngrok domain' do
      helper.request.host = 'accounts.ngrok.dev.example.com'

      expect(helper.ngrok_proxy_in_use?).to be(false)
    end
  end

  describe '#admin_menu' do
    let(:labels) { helper.admin_menu.map(&:label) }

    # Isolate the menu from the session, the log vendor, the Notion webhook and
    # the per-item feature flags. "Proxy Endpoints" is always `enabled: true`, so
    # its visibility depends only on the request host.
    before do
      allow(helper).to receive_messages(
        current_user: nil,
        system_log_url: 'https://logs.example.com',
        notion_webhook: nil
      )
      allow(Flipper).to receive(:enabled?).and_return(false)
    end

    it 'lists Proxy Endpoints when the request arrives through ngrok' do
      helper.request.host = 'larcity-crm.ngrok.dev'

      expect(labels).to include('Proxy Endpoints')
    end

    it 'omits Proxy Endpoints when the request does not arrive through ngrok' do
      helper.request.host = 'localhost'

      expect(labels).not_to include('Proxy Endpoints')
    end
  end
end
