# frozen_string_literal: true

require 'rails_helper'

RSpec.describe UsersHelper, type: :helper do
  let(:image_url) { 'https://example.com/me.png' }
  let(:user) { Fabricate.build(:user, given_name: 'ada', profile: { 'image_url' => image_url }) }

  before do
    allow(helper).to receive(:user_signed_in?).and_return(signed_in)
    allow(helper).to receive(:current_user).and_return(signed_in ? user : nil)
  end

  describe '#avatar_initial' do
    let(:signed_in) { true }

    it 'returns the upcased first letter of the first name' do
      expect(helper.avatar_initial(user)).to eq('A')
    end

    it 'ignores leading whitespace' do
      user.given_name = '  émile'
      expect(helper.avatar_initial(user)).to eq('É')
    end

    it 'returns nil for a blank first name' do
      user.given_name = '   '
      expect(helper.avatar_initial(user)).to be_nil
    end

    it 'returns nil without a user' do
      expect(helper.avatar_initial(nil)).to be_nil
    end
  end

  describe '#profile_avatar_tag' do
    subject(:html) { Nokogiri::HTML.fragment(helper.profile_avatar_tag) }

    context 'when signed in with a profile photo' do
      let(:signed_in) { true }

      it 'renders the photo' do
        expect(html.at('img')['src']).to eq(image_url)
        expect(html.at('span')).to be_nil
      end
    end

    context 'when signed in without a profile photo' do
      let(:signed_in) { true }
      let(:user) { Fabricate.build(:user, given_name: 'ada', profile: {}) }

      it 'renders the first letter of the first name instead of an image' do
        expect(html.at('img')).to be_nil
        expect(html.at('span[role="img"]').text.strip).to eq('A')
      end

      it 'labels the letter avatar for screen readers' do
        expect(html.at('span[role="img"]')['aria-label']).to be_present
      end

      context 'and a blank first name' do
        let(:user) { Fabricate.build(:user, given_name: nil, profile: {}) }

        it 'falls back to the default silhouette' do
          expect(html.at('img')['src']).to include('person-default')
        end
      end
    end

    context 'when signed out' do
      let(:signed_in) { false }

      it 'renders the default silhouette' do
        expect(html.at('img')['src']).to include('person-default')
      end
    end
  end
end
