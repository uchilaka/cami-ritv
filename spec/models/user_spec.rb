# frozen_string_literal: true

# == Schema Information
#
# Table name: users
#
#  id                     :uuid             not null, primary key
#  confirmation_sent_at   :datetime
#  confirmation_token     :string
#  confirmed_at           :datetime
#  current_sign_in_at     :datetime
#  current_sign_in_ip     :string
#  discarded_at           :datetime
#  email                  :string           default(""), not null
#  encrypted_password     :string           default(""), not null
#  failed_attempts        :integer          default(0), not null
#  family_name            :string
#  given_name             :string
#  last_request_at        :datetime
#  last_sign_in_at        :datetime
#  last_sign_in_ip        :string
#  locked_at              :datetime
#  nickname               :string
#  profile                :jsonb
#  providers              :string           default([]), is an Array
#  remember_created_at    :datetime
#  reset_password_sent_at :datetime
#  reset_password_token   :string
#  sign_in_count          :integer          default(0), not null
#  timeout_in             :integer          default(1800)
#  uids                   :jsonb
#  unconfirmed_email      :string
#  unlock_token           :string
#  created_at             :datetime         not null
#  updated_at             :datetime         not null
#
# Indexes
#
#  index_users_on_confirmation_token    (confirmation_token) UNIQUE
#  index_users_on_discarded_at          (discarded_at)
#  index_users_on_email                 (email) UNIQUE
#  index_users_on_reset_password_token  (reset_password_token) UNIQUE
#  index_users_on_unlock_token          (unlock_token) UNIQUE
#
require 'rails_helper'

RSpec.describe User, type: :model do
  let!(:email) { Faker::Internet.email }

  # around do |example|
  #   Sidekiq::Testing.inline! { example.run }
  # end

  subject { Fabricate :user }

  it { should validate_presence_of :email }
  it { should validate_uniqueness_of(:email).case_insensitive }
  xit { should have_many(:identity_provider_profiles).dependent(:destroy) }
  xit { should have_and_belong_to_many(:accounts).inverse_of(:members) }
  xit { should have_and_belong_to_many(:roles).join_table('users_roles') }
  xit { should have_many(:invoices) }

  describe 'callbacks', skip: "this feature isn't available yet" do
    describe ':after_destroy_commit' do
      subject do
        Fabricate(:user_with_provider_profiles, email:, providers: %w[google whatsapp])
      end

      it 'destroys any identity provider profiles' do
        expect(subject.identity_provider_profiles.size).to be(2)
        expect { subject.destroy }.to change { IdentityProviderProfile.count }.by(-2)
      end
    end
  end

  describe '#profile' do
    context 'with phone number' do
      let(:phone_number) { Faker::PhoneNumber.cell_phone }

      subject { Fabricate(:user, email:, phone_number:) }

      it 'supports saving the phone number' do
        parsed_phone_number = Phonelib.parse(phone_number)
        expect(subject.profile['phone_e164']).to eq(parsed_phone_number.full_e164)
      end
    end
  end

  # Discarded users must not authenticate, per the discard gem's Devise guide:
  # https://github.com/jhawthorn/discard#working-with-devise
  describe '#active_for_authentication?' do
    subject { Fabricate(:user, email:, confirmed_at: Time.current) }

    it 'is true for a kept user' do
      expect(subject.active_for_authentication?).to be(true)
    end

    it 'is false for a discarded user who is otherwise confirmed and unlocked' do
      subject.discard!

      expect(subject.confirmed?).to be(true)
      expect(subject.access_locked?).to be(false)
      expect(subject.active_for_authentication?).to be(false)
    end

    it 'is true again after the user is undiscarded' do
      subject.discard!
      subject.undiscard!

      expect(subject.active_for_authentication?).to be(true)
    end
  end

  describe '#discard!' do
    subject { Fabricate(:user, email:, confirmed_at: Time.current) }

    let!(:other_user) { Fabricate(:user, confirmed_at: Time.current) }

    before do
      [subject, subject, other_user].each do |user|
        user.allowlisted_jwts.create!(jti: SecureRandom.uuid, aud: nil, exp: 1.day.from_now)
      end
    end

    # Without this, a token issued before the discard would work again after an undiscard.
    it "revokes only the user's allowlisted JWTs" do
      expect { subject.discard! }.to change(AllowlistedJwt, :count).by(-2)

      expect(subject.allowlisted_jwts.reload).to be_empty
      expect(other_user.allowlisted_jwts.reload.size).to eq(1)
    end
  end

  describe '#inactive_message' do
    subject { Fabricate(:user, email:, confirmed_at: Time.current) }

    it 'is :discarded for a discarded user' do
      subject.discard!

      expect(subject.inactive_message).to eq(:discarded)
    end

    it "keeps Devise's message for a kept user who is locked" do
      subject.lock_access!(send_instructions: false)

      expect(subject.inactive_message).to eq(:locked)
    end
  end

  describe '#admin?', skip: "this feature isn't available yet" do
    subject { Fabricate(:user, email:) }

    context 'when the user has the admin role' do
      before { subject.add_role(:admin) }

      it 'returns true' do
        expect(subject.admin?).to be(true)
      end
    end

    context 'when the user does not have the admin role' do
      it 'returns false' do
        expect(subject.admin?).to be(false)
      end
    end
  end
end
