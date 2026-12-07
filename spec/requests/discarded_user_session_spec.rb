# frozen_string_literal: true

require 'rails_helper'

# A user discarded while signed in must lose their session on the next request. Devise's
# Activatable hook re-checks User#active_for_authentication? whenever Warden loads the
# user from the session, so this exercises the whole path, not just the model method.
RSpec.describe 'Discarded user session', type: :request do
  let(:user) { Fabricate(:user, confirmed_at: Time.current) }

  before { sign_in user }

  context 'when the user is kept' do
    it 'reaches a protected page' do
      get new_invoice_url

      expect(response).to have_http_status(:ok)
    end
  end

  context 'when the user is discarded after signing in' do
    before { user.discard! }

    it 'is signed out and sent to sign in with the discarded message' do
      get new_invoice_url

      expect(response).to redirect_to(new_user_session_url)
      expect(flash[:alert]).to eq(I18n.t('devise.failure.discarded'))
    end
  end
end
