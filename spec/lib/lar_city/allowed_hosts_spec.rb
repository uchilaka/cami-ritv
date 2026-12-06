# frozen_string_literal: true

# Deliberately not rails_helper: the loader runs before the app boots (config/application.rb),
# so it must work with nothing but ActiveSupport loaded, and this spec proves that without
# needing a database.
require 'active_support'
require 'active_support/core_ext/object/blank'
require 'fileutils'
require 'securerandom'
require 'tmpdir'
require_relative '../../../lib/lar_city/allowed_hosts'

module LarCity
  RSpec.describe AllowedHosts do
    describe '.for' do
      subject(:hosts) { described_class.for(env, path:) }

      let(:env) { 'staging' }
      let(:path) { File.join(Dir.tmpdir, "allowed_hosts_spec_#{SecureRandom.hex(4)}.yml") }

      before { File.write(path, yaml) }
      after { FileUtils.rm_f(path) }

      context 'with shared and environment hosts' do
        let(:yaml) do
          <<~YAML
            shared:
              hosts:
                - shared.example.test
            staging:
              hosts:
                - staging.example.test
            production:
              hosts:
                - production.example.test
          YAML
        end

        it 'returns the shared hosts followed by the environment hosts' do
          expect(hosts).to eq(%w[shared.example.test staging.example.test])
        end

        it "leaves out other environments' hosts" do
          expect(hosts).not_to include('production.example.test')
        end

        context 'when given the environment as a symbol' do
          let(:env) { :staging }

          it { expect(hosts).to eq(%w[shared.example.test staging.example.test]) }
        end
      end

      context 'when a host is listed both shared and per environment' do
        let(:yaml) do
          <<~YAML
            shared:
              hosts:
                - dup.example.test
            staging:
              hosts:
                - dup.example.test
                - staging.example.test
          YAML
        end

        it 'lists it once' do
          expect(hosts).to eq(%w[dup.example.test staging.example.test])
        end
      end

      context 'without a shared section' do
        let(:yaml) do
          <<~YAML
            staging:
              hosts:
                - staging.example.test
          YAML
        end

        it { expect(hosts).to eq(%w[staging.example.test]) }
      end

      context 'with an empty shared list' do
        let(:yaml) do
          <<~YAML
            shared:
              hosts: []
            staging:
              hosts:
                - staging.example.test
          YAML
        end

        it { expect(hosts).to eq(%w[staging.example.test]) }
      end

      context 'with ERB in a host' do
        let(:yaml) do
          <<~YAML
            staging:
              hosts:
                - <%= ENV.fetch('LAR331_SPEC_HOSTNAME', 'fallback.example.test') %>
          YAML
        end

        it 'renders it, as config_for does' do
          expect(hosts).to eq(%w[fallback.example.test])
        end
      end

      context 'when the environment has no section' do
        let(:yaml) do
          <<~YAML
            shared:
              hosts:
                - shared.example.test
          YAML
        end

        # A missing section must not quietly authorize only the shared hosts.
        it { expect { hosts }.to raise_error(KeyError, %r{staging}) }
      end

      context 'when an environment uses the old bare-list shape' do
        let(:yaml) do
          <<~YAML
            staging:
              - staging.example.test
          YAML
        end

        it { expect { hosts }.to raise_error(ArgumentError, %r{staging}) }
      end

      context "when an environment's hosts is not a list" do
        let(:yaml) do
          <<~YAML
            staging:
              hosts: staging.example.test
          YAML
        end

        it { expect { hosts }.to raise_error(ArgumentError, %r{staging}) }
      end

      # An empty config.hosts turns HostAuthorization off entirely, so an environment that
      # resolves no hosts must fail to boot rather than allow every Host header.
      context 'when the environment resolves no hosts' do
        let(:yaml) do
          <<~YAML
            shared:
              hosts: []
            staging:
              hosts: []
          YAML
        end

        it { expect { hosts }.to raise_error(ArgumentError, %r{no hosts for staging}) }
      end

      # A blank host would allow an empty Host header, and becomes a CORS origin pattern
      # that matches any origin.
      context 'when a host is blank' do
        let(:yaml) do
          <<~YAML
            staging:
              hosts:
                - staging.example.test
                -
          YAML
        end

        it { expect { hosts }.to raise_error(ArgumentError, %r{blank host in staging}) }
      end

      context 'when a host renders blank from ERB' do
        let(:yaml) do
          <<~YAML
            staging:
              hosts:
                - staging.example.test
                - "<%= '  ' %>"
          YAML
        end

        it { expect { hosts }.to raise_error(ArgumentError, %r{blank host in staging}) }
      end

      context 'when asked for the shared section as an environment' do
        let(:env) { 'shared' }
        let(:yaml) do
          <<~YAML
            shared:
              hosts:
                - shared.example.test
          YAML
        end

        it { expect { hosts }.to raise_error(KeyError, %r{shared}) }
      end
    end

    describe 'config/allowed_hosts.yml' do
      %w[development test beta lab staging production].each do |env|
        it "resolves a non-empty list of hostnames for #{env}" do
          hosts = described_class.for(env, path: File.expand_path('../../../config/allowed_hosts.yml', __dir__))
          expect(hosts).to be_present
          expect(hosts).to all(be_a(String).and(be_present))
        end
      end
    end
  end
end
