# frozen_string_literal: true

module Notion
  class FetchVendorJob < ApplicationJob
    def perform(remote_record_id:, source_event_id: nil)
      source_event = GenericEvent.find(source_event_id) if source_event_id.present?
      Notion::Vendors::DownloadWorkflow.call(remote_record_id:, source_event:)
    end
  end
end
