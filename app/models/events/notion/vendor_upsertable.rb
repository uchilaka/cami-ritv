# frozen_string_literal: true

module Notion
  # Side effect shared by the Notion vendor events: once the event row is
  # created, download the vendor page and upsert a Vendor (LAR-288).
  #
  # after_create_commit, not the after_commit on create and update that
  # BaseEvent uses: PersistEventWorkflow creates the event and then saves it a
  # second time to attach the webhook, which would enqueue the job twice. It
  # also means the webhook (eventable) is still nil when this fires, so the job
  # takes ids only.
  module VendorUpsertable
    extend ActiveSupport::Concern

    included do
      after_create_commit :enqueue_vendor_upsert
    end

    def enqueue_vendor_upsert
      return unless Flipper.enabled?(:feat__notion_async_fetch_vendor)

      Notion::FetchVendorJob.perform_later(remote_record_id:, source_event_id: id)
    end

    # BaseEvent#pull_remote_record fetches the page as a deal. A vendor page is
    # not a deal, so vendor events opt out of it.
    def pull_remote_record; end
  end
end
