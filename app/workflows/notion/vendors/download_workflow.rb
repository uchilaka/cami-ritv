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
        # The value is left out of the message: it is unverified webhook input
        # of any length, and the message ends up in the error log.
        raise ArgumentError, 'Invalid Notion page id' unless NOTION_ID_FORMAT.match?(page_id.to_s)

        context.record_data = Notion::Client.new.get_entity(id: page_id, type: 'page')
        raise 'No data returned from Notion' if record_data.blank?

        verify_vendor_database!(record_data)
        record_data
      end

      # The webhook payload says which database a page belongs to, but webhook
      # signatures are not verified yet, so that claim can be forged. Trust only
      # the parent Notion returned for the page itself.
      def verify_vendor_database!(page)
        expected = vendor_database_id
        actual = page.dig('parent', 'database_id')
        return if expected.present? && normalize_id(actual) == normalize_id(expected)

        raise ArgumentError, 'Notion page is not in the vendor database'
      end

      def vendor_database_id
        webhook = source_event&.eventable || ::Webhook.find_by(slug: 'notion')
        webhook&.data&.dig('vendor_database_id')
      end

      def normalize_id(id)
        id.to_s.delete('-').downcase
      end

      # Vendors are linked to their Notion page by metadata['notion_page_id']
      # rather than a dedicated column, so this slice needs no migration.
      # AccountsController strips the key from user-submitted metadata so a
      # member can't claim another vendor's page. The lookup is a sequential
      # scan with no uniqueness guarantee.
      # TODO: [LAR-704] Unique index (or dedicated column) for the Notion link.
      def upsert_vendor(page)
        properties = page['properties'] || {}
        vendor = Vendor.find_by("metadata->>'notion_page_id' = ?", page['id']) || Vendor.new
        vendor.display_name = title_from(properties)
        # A blank Notion email leaves the vendor's email alone rather than clearing it.
        email = first_value_of_type(properties, 'email')
        vendor.email = email if email.present?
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

      # TODO: [LAR-703] Alert a Slack channel on these error logs.
      # TODO: [LAR-702] Notify admins when a new Vendor is created (in #call).
      def handle_failure(error)
        source_event.fail! if source_event&.may_fail?
        Rails.logger.error(
          I18n.t('workflows.notion.vendors.download_workflow.errors.log',
                 page_id: loggable_page_id, error: error.message),
          error:, source_event_id: source_event&.id
        )
        context.fail!(message: error.message, error:)
      end

      # Only a well-formed id goes in the log line; anything else is unverified
      # webhook input of any length (see fetch_page).
      def loggable_page_id
        NOTION_ID_FORMAT.match?(page_id.to_s) ? page_id : '(invalid id)'
      end
    end
  end
end
