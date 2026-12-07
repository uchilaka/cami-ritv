# frozen_string_literal: true

require 'rails_helper'

# Exercises the Rack::Cors config in config/initializers/cors.rb through the real
# middleware stack. A preflight is answered by Rack::Cors itself, so these examples
# never reach a controller. The hosts come from the `test` list in
# config/allowed_hosts.yml.
RSpec.describe 'CORS origins', type: :request do
  def preflight(origin)
    options '/api/v2/invoices',
            headers: {
              'Origin' => origin,
              'Access-Control-Request-Method' => 'GET',
              'Access-Control-Request-Headers' => 'Authorization',
            }
  end

  shared_examples 'an allowed origin' do |origin|
    it "allows #{origin}" do
      preflight(origin)
      expect(response.headers['Access-Control-Allow-Origin']).to eq(origin)
    end
  end

  shared_examples 'a rejected origin' do |origin|
    it "rejects #{origin}" do
      preflight(origin)
      expect(response.headers['Access-Control-Allow-Origin']).to be_nil
    end
  end

  # TODO(LAR-705): cover the localhost:$PORT and 127.0.0.1:$PORT string origins.
  it_behaves_like 'an allowed origin', 'https://accounts.larcity.test'
  it_behaves_like 'an allowed origin', 'http://accounts.larcity.test:3000'
  it_behaves_like 'an allowed origin', 'https://accounts.larcity.ngrok.test'

  # A lookalike domain that only starts with an allowed host.
  it_behaves_like 'a rejected origin', 'https://accounts.larcity.test.attacker.tld'
  # An unescaped `.` in the host would match any character here.
  it_behaves_like 'a rejected origin', 'https://accountsXlarcity.test'
  # A port must be digits only, so this can't smuggle a host in after the colon.
  it_behaves_like 'a rejected origin', 'https://accounts.larcity.test:evil.tld'
  # Nothing may follow the host and port, so `\z` (not `$`) ends the pattern.
  it_behaves_like 'a rejected origin', 'https://accounts.larcity.test/x'
  # The separate lar.city pattern is anchored too.
  it_behaves_like 'a rejected origin', 'https://accounts.lar.city.attacker.tld'
end
