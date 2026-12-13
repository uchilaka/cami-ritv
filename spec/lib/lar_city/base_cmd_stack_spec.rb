# frozen_string_literal: true

require 'rails_helper'
require 'lar_city/base_cmd_stack'

RSpec.describe LarCity::BaseCmdStack do
  let(:command_class) do
    Class.new(Thor::Group) do
      include LarCity::BaseCmdStack

      def self.name = 'BaseCmdStackSpecCommand'
    end
  end
  let(:command) { command_class.new([], {}, {}) }
  let(:base_env) do
    {
      APP_DATABASE_HOST: 'db.example.test',
      APP_DATABASE_PORT: '16032',
      APP_DATABASE_USER: 'app_user',
      APP_DATABASE_NAME_CRM: 'twenty_crm_test',
      PG_DATABASE_HOST: nil,
      PG_DATABASE_PORT: nil,
    }
  end

  describe '#crm_database_config_from_env' do
    subject(:config) { command.send(:crm_database_config_from_env) }

    context 'without PG_DATABASE_* overrides' do
      it 'uses the consolidated app database server' do
        ClimateControl.modify(base_env) do
          expect(config).to include(host: 'db.example.test', port: '16032')
        end
      end
    end

    context 'with PG_DATABASE_* overrides' do
      it 'uses the overrides' do
        ClimateControl.modify(base_env.merge(PG_DATABASE_HOST: 'crm.example.test', PG_DATABASE_PORT: '5433')) do
          expect(config).to include(host: 'crm.example.test', port: '5433')
        end
      end
    end
  end

  describe '#db_health_check?' do
    # Runnable#run joins its arguments with spaces and hands the string to a shell, so
    # the assertion is on the argv that shell would produce, not on run's arguments.
    let(:argv) do
      captured = nil
      allow(command).to receive(:run) do |*args, **|
        captured = args
        'accepting connections'
      end
      command.send(:db_health_check?, target: :crm)
      Shellwords.split(captured.join(' '))
    end

    it 'runs pg_isready against the target database' do
      ClimateControl.modify(base_env) do
        expect(argv).to eq(%w[pg_isready --port 16032 -U app_user -h db.example.test -d twenty_crm_test])
      end
    end

    context 'when a connection value carries shell metacharacters' do
      let(:hostile) { "db; touch /tmp/pwned; echo 'x" }

      it 'passes the value as a single literal argument' do
        ClimateControl.modify(base_env.merge(PG_DATABASE_HOST: hostile)) do
          expect(argv.each_cons(2)).to include(['-h', hostile])
          expect(argv).not_to include('touch')
        end
      end
    end
  end
end
