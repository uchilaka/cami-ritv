# frozen_string_literal: true

require 'rails_helper'
require 'devise/jwt/test_helpers'

# End-to-end coverage of JWT revocation through the Rack stack: the warden-jwt_auth
# strategy authenticates the Bearer token, and its RevocationManager middleware
# revokes it on DELETE /users/sign_out (config/initializers/devise.rb).
#
# Tokens come from Devise::JWT::TestHelpers.auth_headers, as the devise-jwt testing
# guide recommends. POST /users/sign_in is the passwordless (magic link) flow, so it
# never returns a token a spec could capture.
#
# https://github.com/waiting-for-dev/devise-jwt?tab=readme-ov-file#testing
RSpec.describe 'JWT revocation', type: :request do
  let(:user) { Fabricate(:user, confirmed_at: Time.current) }
  let(:headers) { { 'Accept' => 'application/json' } }
  # Eager so every example starts with the token already allowlisted
  # (auth_headers calls User#on_jwt_dispatch).
  let!(:auth_headers) { Devise::JWT::TestHelpers.auth_headers(headers, user) }

  # Any endpoint behind ApplicationController#authenticate_user! will do; this one
  # is cheap and JSON-only.
  let(:protected_path) { '/api/v1/features' }

  it 'authenticates a request carrying an allowlisted token' do
    get protected_path, headers: auth_headers

    expect(response).to have_http_status(:ok)
  end

  it 'rejects a request with no token' do
    get(protected_path, headers:)

    expect(response).to have_http_status(:unauthorized)
  end

  it 'rejects a token whose allowlist entry is gone' do
    user.allowlisted_jwts.delete_all

    get protected_path, headers: auth_headers

    expect(response).to have_http_status(:unauthorized)
  end

  describe 'DELETE /users/sign_out' do
    it 'removes the token from the allowlist' do
      expect { delete destroy_user_session_path, headers: auth_headers }
        .to change { user.allowlisted_jwts.count }.from(1).to(0)
    end

    it 'makes the same token unusable afterwards' do
      delete destroy_user_session_path, headers: auth_headers
      get protected_path, headers: auth_headers

      expect(response).to have_http_status(:unauthorized)
    end

    it "keeps the user's other tokens valid" do
      other_session = Devise::JWT::TestHelpers.auth_headers(headers, user)

      delete destroy_user_session_path, headers: auth_headers
      get protected_path, headers: other_session

      expect(response).to have_http_status(:ok)
    end
  end
end
