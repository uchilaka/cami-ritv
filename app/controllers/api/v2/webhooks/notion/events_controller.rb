# frozen_string_literal: true

module API
  module V2
    module Webhooks
      module Notion
        class EventsController < ApplicationController
          # before_action :set_event, only: %i[create]
          skip_before_action :authenticate_user!
          # Request authenticity for #create is the X-Notion-Signature check, wired into
          # CSRF protection through verified_request? below rather than by skipping it.

          # TODO: Validate event payload
          #   https://developers.notion.com/reference/webhooks#step-3-validating-event-payloads-recommended
          def create
            # TODO: Look into why page.created events are not capturing any metadata
            result =
              if request_verification_token.present?
                ::Notion::RegisterVerificationTokenWorkflow
                  .call(webhook:, verification_token: request_verification_token)
              else
                event.validate!
                ::Notion::HandlePageEventWorkflow.call(webhook:, event:)
              end
            http_status = result.response_http_status || 500
            head http_status
          rescue ActiveModel::ValidationError => e
            Rails.logger.error('Failed to process Notion event', webhook_event_params:, message: e.message)
            render json: { errors: e.message }, status: :unprocessable_entity
          end

          def deal
            render json: { message: 'Not implemented yet' }, status: :not_implemented
          end

          protected

          def webhook
            @webhook ||= ::Webhook.find_by(slug: 'notion')
          end

          def event
            @event ||= ::Notion::Event.new(webhook_event_params)
          end

          private

          def request_signature_header
            request.headers['HTTP_X_NOTION_SIGNATURE']
          end

          # def set_event
          #   @event = ::Notion::Event.new(webhook_event_params)
          #   @event.validate!
          # rescue ActiveModel::ValidationError => e
          #   render json: { errors: e.message }, status: :unprocessable_entity
          # end

          def webhook_verification_params
            params.permit(:verification_token)
          end

          def webhook_event_params
            params
              .expect(
                event: [
                  :id,
                  :type,
                  :timestamp,
                  :workspace_id,
                  :workspace_name,
                  :subscription_id,
                  :integration_id,
                  :attempt_number,
                  entity: %i[id type],
                  data: [
                    parent: %i[id type],
                  ],
                  authors: [
                    %i[id type],
                  ],
                ]
              )
          end

          # Only sent during webhook setup for verification
          def request_verification_token
            webhook_verification_params[:verification_token]
          end

          # Notion calls #create server to server, with no session and so no CSRF token:
          # deferring to super there would reject every request whenever forgery
          # protection is on. The signature over the raw body authenticates it instead.
          # Other actions keep Rails' default check.
          def verified_request?
            return super unless action_name == 'create'
            # The one-time setup request delivers the token Notion would sign with, so
            # it cannot be signed.
            return true if request_verification_token.present?

            ::Notion::VerifyRequestWorkflow
              .call(webhook:, signature_header: request_signature_header, body: request.raw_post)
              .success?
          end

          # Answer a bad or missing signature with 401 rather than the default
          # InvalidAuthenticityToken exception, which a webhook caller can't act on.
          def handle_unverified_request
            return super unless action_name == 'create'

            head :unauthorized
          end
        end
      end
    end
  end
end
