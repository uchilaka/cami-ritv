# frozen_string_literal: true

require 'rails_helper'
require 'commands/lar_city/cli/services_cmd'

RSpec.describe LarCity::CLI::ServicesCmd do
  subject(:command) { described_class.new }

  let(:mock_options) { { dry_run: true } }

  before do
    allow(command).to receive(:run)
    allow(command).to receive(:say)
    allow(command).to receive(:say_error)
    allow(command).to receive(:say_info)
    allow(command).to receive(:say_success)
    allow(command).to receive(:say_highlight)
    allow(command).to receive(:print_line_break)
    allow(command).to receive(:options).and_return(mock_options)
  end

  describe '#daemonize' do
    before do
      allow(FileUtils).to receive(:chmod)
      allow(File).to receive(:write)
      allow(command).to receive(:config_file_exists?).and_return(false)
      allow(command).to receive(:config_file_from).and_return('com.larcity.cami.plist')
      allow(command).to receive(:config_file).and_return('/path/to/com.larcity.cami.plist')
      allow(ERB).to receive(:new).and_return(double(result: 'plist_config'))
      allow(File).to receive(:read).and_return('template')
    end

    context 'when in test environment' do
      context 'with force option' do
        let(:mock_options) { { dry_run: true, force: true } }

        before do
          allow(command).to receive(:options).and_return(mock_options)
          command.daemonize
        end

        it { expect(command).not_to have_received(:say_error) }
      end

      context 'without force option' do
        before do
          allow(command).to receive(:options).and_return({ dry_run: true })
          command.daemonize
        end

        it { expect(command).to have_received(:say_error).with('Skipping daemonize in test environment.') }
      end
    end

    context 'when config file exists' do
      it 'does not overwrite without force' do
        allow(command).to receive(:config_file_exists?).and_return(true)
        allow(command).to receive(:options).and_return({ force: false })
        command.daemonize
        expect(File).not_to have_received(:write)
      end
    end
  end

  describe 'lookup command definition' do
    subject(:lookup_command) { described_class.commands['lookup'] }

    # LAR-326: --name was declared but never read, so it silently did nothing.
    it 'does not declare a --name option' do
      expect(lookup_command.options.keys.map(&:to_s)).not_to include('name')
    end

    it 'uses "look up" as the verb in its description' do
      expect(lookup_command.description).to eq('Look up a service process')
    end
  end

  describe '#lookup' do
    # `run` only parses lines when the caller passes a block, so the stub yields these
    # canned `lsof -iTCP -sTCP:LISTEN -P -n` lines to whatever block #lookup supplies.
    let(:lsof_lines) do
      [
        'COMMAND   PID USER   FD   TYPE DEVICE SIZE/OFF NODE NAME',
        'node     1234 user   22u  IPv4  25812      0t0  TCP *:3000 (LISTEN)',
        'python   5678 user   10u  IPv4  25814      0t0  TCP 127.0.0.1:8080 (LISTEN)',
        'truncated line',
      ]
    end
    let(:configured_ports) { %w[3000 8080] }
    let(:lookup_by_configured_ports_enabled) { false }

    before do
      allow(command).to receive(:configured_ports).and_return(configured_ports)
      allow(command).to receive(:ap)
      allow(Flipper).to receive(:enabled?).and_call_original
      allow(Flipper).to receive(:enabled?)
                          .with(:feat__lookup_by_configured_ports)
                          .and_return(lookup_by_configured_ports_enabled)
      allow(command).to receive(:run) do |*_args, **_kwargs, &block|
        lsof_lines.each { |line| block.call(line) } if block
        nil
      end
    end

    context 'when no ports are configured' do
      let(:configured_ports) { [] }

      it 'prints an error message' do
        command.lookup
        expect(command).to have_received(:say) do |*args|
          expect(args).to eq(['No configured ports found. Please ensure your environment variables are set correctly.', :red])
        end
      end
    end

    context 'when no port is given and lookup by configured ports is disabled' do
      it 'asks for a port and runs nothing' do
        command.lookup
        expect(command).to have_received(:say_highlight)
                             .with(I18n.t('commands.services.lookup.no_port_specified_msg'))
        expect(command).not_to have_received(:run)
      end
    end

    context 'when no port is given and lookup by configured ports is enabled' do
      let(:lookup_by_configured_ports_enabled) { true }

      it 'greps the listening ports for every configured port' do
        command.lookup
        expect(command).to have_received(:run)
                             .with('sudo', "lsof -iTCP -sTCP:LISTEN -P -n | grep -E '\\b3000|8080\\b'", eval: true)
      end
    end

    context 'when a port is given' do
      let(:mock_options) { { port: } }

      context 'with a service listening on it' do
        let(:port) { '8080' }

        it 'prints only the matching service' do
          command.lookup
          expect(command).to have_received(:ap)
                               .with([{ command: 'python', pid: '5678', user: 'user', port: '127.0.0.1:8080' }])
        end
      end

      context 'with nothing listening on it' do
        let(:port) { '9999' }

        it 'says no service was found' do
          command.lookup
          expect(command).to have_received(:say_info).with('No service found listening on 9999')
          expect(command).not_to have_received(:ap)
        end
      end

      # A port that is only a suffix of a listening port (80 vs 8080) must not match.
      context 'with a port that only suffixes a listening port' do
        let(:port) { '80' }

        it 'does not match the longer port' do
          command.lookup
          expect(command).to have_received(:say_info).with('No service found listening on 80')
        end
      end
    end
  end

  describe '#kill_process' do
    it 'kills the process with the given pid' do
      allow(command).to receive(:options).and_return({ pid: '12345' })
      command.kill_process
      expect(command).to have_received(:run) do |*args|
        expect(args).to eq(['kill -9', '12345'])
      end
    end
  end

  describe '#connect' do
    it 'connects to the app-store service for the database' do
      allow(command).to receive(:options).and_return({ database: true })
      allow(command).to receive(:service_connect_command).and_return('psql command')
      command.connect
      expect(command).to have_received(:run) do |*args|
        expect(args).to eq(['docker compose', 'exec', 'app-store', 'psql command'])
      end
    end

    # Guards the APP_DATABASE_NAME -> APP_DATABASE_NAME_PRIMARY rename. APP_DATABASE_NAME is
    # unset here on purpose: reverting the name makes ENV.fetch raise KeyError, #connect
    # swallows it in its StandardError rescue, and #run is never called -- so asserting on
    # the generated command is what catches the regression.
    it 'builds the psql command from the primary database name' do
      allow(command).to receive(:options).and_return({ database: true })

      with_modified_env(
        APP_DATABASE_NAME: nil,
        APP_DATABASE_NAME_PRIMARY: 'sails_test',
        APP_DATABASE_USER: 'sails'
      ) do
        command.connect
      end

      expect(command).to have_received(:run) do |*args|
        expect(args).to \
          eq(
            [
              'docker compose', 'exec', 'app-store',
              'psql -h db.cami.larcity --port 5432 -U sails sails_test',
            ]
          )
      end
    end
  end

  # Assert the COMMAND, not the argument list -- LarCity::CLI::Runnable#run takes *args
  # and joins them, so pinning the split tests how the string was assembled rather than
  # what runs. Mirrors spec/lib/commands/init_app_spec.rb, so both callers of
  # LarCity::CLI::ServiceNetworks are checked the same way.
  describe '#start' do
    let(:commands) { [] }

    before do
      allow(command).to receive(:options).and_return({ profile: 'batteries-included' })
      allow(command).to receive(:list_of_networks).and_return(existing_networks)
      allow(command).to receive(:run) { |*args| commands << args.compact.join(' ') }
      command.start
    end

    context 'when every compose network already exists' do
      # Stub the network LOOKUP rather than one name: SERVICE_NETWORKS holds strings, so
      # a `.with(:'larcity-apps-net')` symbol stub never matched, and stubbing a single
      # name left the other two calls unstubbed -- rspec then raised rather than
      # returning.
      let(:existing_networks) { LarCity::CLI::ServiceNetworks::SERVICE_NETWORKS }

      it 'creates no networks' do
        expect(commands.grep(%r{docker network create})).to be_empty
      end

      it 'starts the services' do
        expect(commands).to eq(
          [
            [
              'docker compose --profile batteries-included up --detach',
              '&&',
              'docker compose --profile batteries-included logs --follow --since 5m',
            ].join(' '),
          ]
        )
      end
    end

    context 'when the compose networks are missing' do
      let(:existing_networks) { %w[bridge host none] }

      it 'creates every missing network' do
        expect(commands).to include(
          'docker network create larcity_apps --driver bridge --ipv6=false',
          'docker network create larcity-beta-net --driver bridge --ipv6=false',
          'docker network create larcity-apps-net --driver bridge --ipv6=false'
        )
      end

      # The regression this guards: .docker/bin/start-essential ran `compose up` without
      # provisioning, so the `external: true` networks were missing on a clean machine.
      it 'provisions them before running compose up' do
        last_create = commands.rindex { |c| c.start_with?('docker network create') }
        first_up = commands.index { |c| c.start_with?('docker compose') }

        expect(last_create).to be < first_up
      end
    end
  end

  describe '#info' do
    it 'lists the services' do
      allow(command).to receive(:options).and_return({ profile: 'batteries-included' })
      command.info
      expect(command).to have_received(:run) do |*args|
        expect(args).to eq(['docker compose', '--profile batteries-included', 'ps'])
      end
    end
  end

  describe '#logs' do
    it 'shows the logs of the services' do
      allow(command).to receive(:options).and_return({ profile: 'batteries-included' })
      command.logs
      expect(command).to have_received(:run) do |*args|
        expect(args).to eq(['docker compose', '--profile batteries-included', 'logs --follow --since 5m'])
      end
    end
  end

  describe '#stop' do
    it 'stops the services' do
      allow(command).to receive(:options).and_return({ profile: 'batteries-included' })
      command.stop
      expect(command).to have_received(:run) do |*args|
        expect(args).to eq(['docker compose', '--profile batteries-included', 'stop'])
      end
    end
  end

  describe '#teardown' do
    before { command.teardown }

    context 'when no service is specified' do
      let(:mock_options) { { dry_run: true, profile: 'batteries-included', service: [] } }

      it 'tears down all services' do
        expect(command).to have_received(:run) do |*args|
          expect(args).to eq(['docker compose', '--profile batteries-included', 'down --remove-orphans --volumes'])
        end
      end
    end

    shared_examples 'teardown logic for services' do |*service_keys|
      let(:mock_options) { { dry_run: true, service: service_keys } }

      service_keys.each do |service|
        it "tears down the #{service} service" do
          [
            ['docker compose stop', service, inline: true],
            ['docker compose rm', '--force', '--volumes', service, inline: true],
          ].each do |expected_args|
            expect(command).to have_received(:run).with(*expected_args)
          end
        end
      end
    end

    context 'when a service is specified' do
      let(:mock_options) { { dry_run: true, service: %w[web] } }

      it_behaves_like 'teardown logic for services', 'web'
    end

    context 'when multiple services are specified' do
      let(:mock_options) { { dry_run: true, service: %w[web worker] } }

      it_behaves_like 'teardown logic for services', 'web', 'worker'
    end
  end
end
