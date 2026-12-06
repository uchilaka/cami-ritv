# frozen_string_literal: true

require 'rails_helper'

# Covers the devise-jwt Allowlist revocation strategy that User includes
# (app/models/user.rb). Under this strategy a token is valid only while a
# matching (jti, aud) row exists in allowlisted_jwts for its user, so these
# examples run against the real table rather than stubbing the association.
#
# https://github.com/waiting-for-dev/devise-jwt?tab=readme-ov-file#allowlist
RSpec.describe User, 'JWT revocation strategy (Allowlist)', type: :model do
  let(:user) { Fabricate(:user) }
  let(:other_user) { Fabricate(:user) }

  # Encodes a real token the same way warden-jwt_auth does on dispatch, so the
  # payload carries the claims (jti, aud, exp, sub, scp) the strategy reads.
  def encode_for(record, aud: nil)
    Warden::JWTAuth::UserEncoder.new.call(record, :user, aud)
  end

  def dispatch_for(record, aud: nil)
    token, payload = encode_for(record, aud:)
    record.on_jwt_dispatch(token, payload)
    payload
  end

  it 'is the revocation strategy devise-jwt uses for the user scope' do
    expect(Warden::JWTAuth.config.revocation_strategies[:user]).to eq(described_class)
  end

  describe '#on_jwt_dispatch' do
    it 'allowlists the token jti, aud and exp for the user' do
      token, payload = encode_for(user, aud: 'web')

      expect { user.on_jwt_dispatch(token, payload) }.to change { user.allowlisted_jwts.count }.by(1)

      jwt = user.allowlisted_jwts.last
      expect(jwt).to have_attributes(jti: payload['jti'], aud: 'web')
      expect(jwt.exp.to_i).to eq(payload['exp'])
    end
  end

  describe '.jwt_revoked?' do
    it 'is false for a token allowlisted for that user' do
      payload = dispatch_for(user)

      expect(described_class.jwt_revoked?(payload, user)).to be(false)
    end

    it 'is true for a token that was never allowlisted' do
      _token, payload = encode_for(user)

      expect(described_class.jwt_revoked?(payload, user)).to be(true)
    end

    it 'is true when the jti is allowlisted for another user' do
      payload = dispatch_for(other_user)

      expect(described_class.jwt_revoked?(payload, user)).to be(true)
    end

    it 'is true when the aud claim does not match the allowlisted one' do
      payload = dispatch_for(user, aud: 'web')

      expect(described_class.jwt_revoked?(payload.merge('aud' => 'mobile'), user)).to be(true)
    end
  end

  describe '.revoke_jwt' do
    it 'removes the allowlisted token so it reads as revoked' do
      payload = dispatch_for(user)

      described_class.revoke_jwt(payload, user)

      expect(described_class.jwt_revoked?(payload, user)).to be(true)
    end

    it "leaves the user's other allowlisted tokens in place" do
      revoked = dispatch_for(user)
      kept = dispatch_for(user)

      described_class.revoke_jwt(revoked, user)

      expect(user.allowlisted_jwts.pluck(:jti)).to contain_exactly(kept['jti'])
    end

    it 'does nothing for a token that was never allowlisted' do
      dispatch_for(user)
      _token, unknown = encode_for(user)

      expect { described_class.revoke_jwt(unknown, user) }.not_to(change { AllowlistedJwt.count })
    end
  end
end
