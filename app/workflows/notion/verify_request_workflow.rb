# frozen_string_literal: true

require 'openssl'

module Notion
  # Checks the X-Notion-Signature header Notion sends with each webhook event.
  #
  # Notion signs the raw request body: "sha256=" followed by the hex HMAC-SHA256 of the
  # body, keyed with the verification token it delivered during webhook setup. The body
  # must be the exact bytes received (request.raw_post); re-serialising parsed params can
  # change key order or spacing and will never match.
  # https://developers.notion.com/reference/webhooks#step-3-validating-event-payloads-recommended
  #
  # Inputs: webhook, signature_header, body. Fails closed when any of them, or the
  # webhook's verification token, is missing.
  class VerifyRequestWorkflow
    include Interactor

    def self.expected_signature(verification_token:, body:)
      "sha256=#{OpenSSL::HMAC.hexdigest('SHA256', verification_token, body)}"
    end

    def call
      return if Utils.skip_signature_validation?

      verification_token = context.webhook&.verification_token
      signature_header = context.signature_header
      context.fail!(message: 'Invalid signature') if verification_token.blank? || signature_header.blank?

      expected_signature = self.class.expected_signature(verification_token:, body: context.body.to_s)
      # secure_compare compares bytes, so the header's ASCII-8BIT encoding (as Rack hands it
      # over) against this UTF-8 string is not a mismatch.
      result = ActiveSupport::SecurityUtils.secure_compare(expected_signature, signature_header)
      context.fail!(message: 'Invalid signature') unless result
    end
  end
end
