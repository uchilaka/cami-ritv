# frozen_string_literal: true

require 'rails_helper'

RSpec.describe 'Notion vendor event upsert side effect', type: :model do
  include ActiveJob::TestHelper

  let(:webhook) { Fabricate(:notion_webhook) }

  # Both async fetch flags on: a vendor event must enqueue the vendor job and
  # never the deal job it would otherwise inherit from Notion::BaseEvent.
  before do
    Flipper.enable(:feat__notion_async_fetch_vendor)
    Flipper.enable(:feat__notion_async_fetch_deal)
  end

  after do
    Flipper.disable(:feat__notion_async_fetch_vendor)
    Flipper.disable(:feat__notion_async_fetch_deal)
  end

  %i[vendor_created vendor_updated].each do |variant|
    context "for a #{variant} event" do
      let(:metadatum) { Fabricate(:notion_webhook_event_metadatum, variant:) }
      # A `def` can't see the block-local `variant`, so the fabricator name goes through a let.
      let(:event_fabricator) { :"#{variant}_event" }

      # Mirrors Notion::PersistEventWorkflow: create, then attach the webhook and save again.
      def persist_event(metadatum)
        event = Fabricate(event_fabricator, metadatum:)
        event.eventable = webhook
        event.save!
        event
      end

      it 'enqueues the vendor fetch job once, with the event and page ids' do
        event = nil
        expect { event = persist_event(metadatum) }
          .to have_enqueued_job(Notion::FetchVendorJob).exactly(:once)
        expect(Notion::FetchVendorJob)
          .to have_been_enqueued.with(remote_record_id: metadatum.remote_record_id, source_event_id: event.id)
      end

      it 'does not enqueue the deal fetch job' do
        expect { persist_event(metadatum) }.not_to have_enqueued_job(Notion::FetchDealJob)
      end

      context 'when the vendor flag is off' do
        before { Flipper.disable(:feat__notion_async_fetch_vendor) }

        it 'enqueues nothing' do
          expect { persist_event(metadatum) }.not_to have_enqueued_job(Notion::FetchVendorJob)
        end
      end
    end
  end
end
