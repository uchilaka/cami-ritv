# frozen_string_literal: true

require 'rails_helper'

# Contracts for settings that differ by environment in config/environments/*.rb.
#
# A test run only ever boots the test environment, so nothing else exercises what the
# development, staging and production files actually assign. These specs evaluate the real
# files against a recording `config`, so editing one of them is what makes a spec fail --
# not a copy of its logic kept here.
RSpec.describe 'config/environments' do
  # Loads config/environments/<environment>.rb as if booting that environment, and returns
  # what it assigned, keyed by config path.
  def evaluate_environment(environment)
    recorder = ConfigRecorder.new
    allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new(environment))
    allow(Rails.application).to receive(:configure) { |&block| recorder.instance_eval(&block) }
    load Rails.root.join("config/environments/#{environment}.rb").to_s
    recorder.assignments
  end

  describe 'action_mailer.default_url_options' do
    subject(:default_url_options) do
      evaluate_environment(environment).fetch('action_mailer.default_url_options')
    end

    let(:hostname) { 'accounts.larcity.test' }

    around do |example|
      with_modified_env(HOSTNAME: hostname, PORT: '3000') { example.run }
    end

    # AppUtils memoizes the hostname, so a value from an earlier example (or from boot)
    # would otherwise win over the HOSTNAME set above.
    before do
      AppUtils.instance_variable_set(:@hostname, nil)
      # development.rb builds SMTP settings from credentials when real SMTP is on; that is
      # not what this spec is about, so keep it on the local branch.
      allow(AppUtils).to receive(:configure_real_smtp?).and_return(false)
    end

    after { AppUtils.instance_variable_set(:@hostname, nil) }

    # Links in development mail must open on the machine that sent them, so the port is
    # kept -- unless a proxy in front of the app already terminates on the default port.
    context 'in development' do
      let(:environment) { 'development' }

      it 'links to the hostname and the local port' do
        expect(default_url_options).to eq(host: 'accounts.larcity.test', port: '3000')
      end

      context 'behind an ngrok tunnel' do
        let(:hostname) { 'accounts.larcity.ngrok.app' }

        it 'drops the port' do
          expect(default_url_options).to eq(host: 'accounts.larcity.ngrok.app')
        end
      end

      context 'behind a Tailscale proxy' do
        let(:hostname) { 'accounts.tunnel.larcity.dev' }

        it 'drops the port' do
          expect(default_url_options).to eq(host: 'accounts.tunnel.larcity.dev')
        end
      end
    end

    # Deployed environments always sit behind a proxy on the default port, so a PORT in
    # the container's environment must never leak into links sent to users.
    {
      'staging' => 'accounts.staging.larcity.tech',
      'production' => 'accounts.lar.city',
    }.each do |deployed_environment, default_host|
      context "in #{deployed_environment}" do
        let(:environment) { deployed_environment }

        it 'links to HOSTNAME without a port' do
          expect(default_url_options).to eq(host: 'accounts.larcity.test')
        end

        context 'when HOSTNAME is not set' do
          let(:hostname) { nil }

          it "falls back to #{default_host}" do
            expect(default_url_options).to eq(host: default_host)
          end
        end
      end
    end
  end
end
