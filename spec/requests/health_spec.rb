# frozen_string_literal: true

require 'rails_helper'

# Uptime monitors (Render, Better Stack) poll these paths. Both are served by
# Rails' built-in Rails::HealthController, which answers 200 once the app has
# booted and 500 if booting raised.
RSpec.describe 'Health check', type: :request do
  %w[/up /healthz].each do |path|
    describe "GET #{path}" do
      it 'responds 200 from the built-in Rails health controller' do
        get path

        expect(response).to have_http_status(:ok)
        expect(controller).to be_a(Rails::HealthController)
      end
    end
  end
end
