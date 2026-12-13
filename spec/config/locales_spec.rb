# frozen_string_literal: true

require 'rails_helper'

# Catch-all strings live under the `globals` namespace in
# config/locales/globals/en.yml (LAR-242). These examples keep the retired
# un-namespaced copies from coming back, and make sure no caller still points
# at a key that no longer exists.
RSpec.describe 'config/locales' do
  # Literal keys passed to t(...) or I18n.t(...). Relative keys (".foo") and
  # interpolated keys can't be checked statically, so they're skipped.
  let(:literal_key) { %r{\b(?:I18n\.)?t\(\s*['"]([a-z_][a-z0-9_]*(?:\.[a-z0-9_]+)+)['"]} }

  let(:en_translations) do
    I18n.backend.send(:init_translations) unless I18n.backend.initialized?
    I18n.backend.send(:translations).fetch(:en)
  end

  it 'has no un-namespaced shared or validators keys' do
    expect(en_translations.keys).not_to include(:shared, :validators)
  end

  it 'resolves every literal translation key used in app/ and lib/' do
    sources = Rails.root.glob('{app,lib}/**/*.{rb,erb}')
    keys = sources.flat_map { |path| path.read.scan(literal_key).flatten }.uniq

    missing = keys.reject { |key| I18n.exists?(key, :en) }
    expect(missing).to be_empty
  end
end
