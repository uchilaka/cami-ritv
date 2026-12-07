# frozen_string_literal: true

module Notion
  module Vendors
    # Downloads a page from the Notion vendor database and upserts the Vendor
    # it describes. Runs as the side effect of a Notion vendor event (see
    # Notion::VendorUpsertable), via Notion::FetchVendorJob.
    #
    # Context in:  remote_record_id (the Notion page id), source_event (optional,
    #              the Notion::Vendor*Event that triggered the download)
    # Context out: record (the saved Vendor), record_data (the raw page)
    class DownloadWorkflow
      include Interactor

      # Notion ids are UUIDs, with or without dashes. The id comes from a
      # webhook payload and ends up in the API request path, so anything else
      # is rejected before a request is made.
      NOTION_ID_FORMAT = %r{\A\h{8}-?\h{4}-?\h{4}-?\h{4}-?\h{12}\z}

      delegate :remote_record_id, :source_event, :record_data, to: :context

      alias page_id remote_record_id

      def call
        source_event.process! if source_event&.may_process?
        context.record = upsert_vendor(fetch_page)
        source_event.complete! if source_event&.may_complete?
        Rails.logger.info(I18n.t('workflows.notion.vendors.download_workflow.completed.log', page_id:),
                          vendor_id: context.record.id)
      rescue StandardError => e
        handle_failure(e)
      end

      private

      def fetch_page
        raise ArgumentError, "Invalid Notion page id: #{page_id.inspect}" unless NOTION_ID_FORMAT.match?(page_id.to_s)

        context.record_data = Notion::Client.new.get_entity(id: page_id, type: 'page')
        raise 'No data returned from Notion' if record_data.blank?

        record_data
      end

      # Vendors are linked to their Notion page by metadata['notion_page_id']
      # rather than a dedicated column, so this slice needs no migration. The
      # lookup is a sequential scan of the vendors; add an expression index on
      # (metadata->>'notion_page_id') if that table grows.
      def upsert_vendor(page)
        properties = page['properties'] || {}
        vendor = Vendor.find_by("metadata->>'notion_page_id' = ?", page['id']) || Vendor.new
        vendor.display_name = title_from(properties)
        vendor.email = first_value_of_type(properties, 'email')
        vendor.metadata = vendor.metadata.to_h.stringify_keys.merge(
          'notion_page_id' => page['id'],
          'notion_url' => page['url']
        )
        vendor.save!
        vendor
      end

      # Every Notion page has exactly one title property, whatever its column
      # is called, so the vendor's name is read from it by type.
      def title_from(properties)
        title = properties.values.find { |property| property['type'] == 'title' }
        (title&.dig('title') || []).pluck('plain_text').join.strip.presence
      end

      def first_value_of_type(properties, type)
        properties.values.find { |property| property['type'] == type }&.dig(type).presence
      end

      # TODO: [LAR-288] Notify admins on success, and alert a Slack channel on
      #   these error logs. Both are separate tickets, per LAR-288.
      def handle_failure(error)
        source_event.fail! if source_event&.may_fail?
        Rails.logger.error(
          I18n.t('workflows.notion.vendors.download_workflow.errors.log', page_id:, error: error.message),
          error:, source_event_id: source_event&.id
        )
        context.fail!(message: error.message, error:)
      end
    end
  end
end
