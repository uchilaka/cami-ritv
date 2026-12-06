# frozen_string_literal: true

# Deliberately NOT rails_helper, for the same reason as compose_configuration_spec.rb:
# these contracts only render templates, so they should not depend on a database.
require 'active_support'
require 'active_support/time'
require 'climate_control'
require 'erb'
require 'open3'
require 'pathname'
require 'tempfile'
require 'yaml'

# The ngrok config templates must render an ngrok agent config v3 file: the `agent:`
# block holds the authtoken and connect_url, and each tunnel is an entry in `endpoints:`.
# `lx-cli:tunnel:init` renders these into the gitignored config/ngrok*.yml files.
RSpec.describe 'ngrok configuration templates' do
  config_dir = Pathname.new(File.expand_path('../config', __dir__))

  expected_upstreams = {
    'ngrok.yml.erb' => { 'larcity-accounts' => '16006', 'larcity-crm' => '3000' },
    'ngrok-via-docker.yml.erb' => {
      'larcity-accounts' => 'host.docker.internal:16006',
      'larcity-crm' => '3000',
    },
  }

  let(:env) { { NGROK_AUTH_TOKEN: 'test-only-token', PORT: nil, CRM_SERVICE_PORT: '3000' } }

  def render(template, env)
    ClimateControl.modify(env) { ERB.new(template.read).result }
  end

  expected_upstreams.each do |template_name, upstreams|
    context "with config/#{template_name}" do
      let(:template) { config_dir.join(template_name) }
      let(:rendered) { render(template, env) }
      let(:config) { YAML.safe_load(rendered) }
      let(:endpoints) { config.fetch('endpoints').to_h { |endpoint| [endpoint.fetch('name'), endpoint] } }

      it 'declares agent config version 3' do
        expect(config['version']).to eq('3')
      end

      it 'keeps agent settings in the agent block, not at the top level' do
        expect(config.keys).not_to include('authtoken', 'region', 'tunnels')
        expect(config['agent']).to eq(
          'authtoken' => 'test-only-token',
          'connect_url' => 'connect.us.ngrok-agent.com:443'
        )
      end

      it 'serves each endpoint on its reserved ngrok.dev domain over https' do
        expect(endpoints.transform_values { |endpoint| endpoint['url'] }).to eq(
          'larcity-accounts' => 'https://accounts.larcity.ngrok.dev',
          'larcity-crm' => 'https://larcity-crm.ngrok.dev'
        )
      end

      it 'forwards each endpoint to its local upstream, defaulting PORT to 16006' do
        expect(endpoints.transform_values { |endpoint| endpoint.dig('upstream', 'url').to_s }).to eq(upstreams)
      end

      context 'when NGROK_AUTH_TOKEN is unset' do
        let(:env) { super().merge(NGROK_AUTH_TOKEN: nil) }

        it 'omits the authtoken so the agent falls back to its own config' do
          expect(config['agent']).not_to have_key('authtoken')
        end
      end

      it 'passes `ngrok config check`' do
        skip 'ngrok CLI not installed' unless system('command -v ngrok > /dev/null 2>&1')

        Tempfile.create(['ngrok', '.yml']) do |file|
          file.write(rendered)
          file.flush
          output, status = Open3.capture2e('ngrok', 'config', 'check', '--config', file.path)
          expect(status).to be_success, output
        end
      end
    end
  end
end
