# frozen_string_literal: true

# spec/lib/commands/restore_db_spec.rb
require 'rails_helper'
require 'commands/restore_db'

RSpec.describe RestoreDb do
  let(:target) { 'primary' }
  let(:options) { { target:, latest_backup: false } }
  let(:instance) { described_class.new([], options, {}) }
  let(:db_config) do
    { username: 'user', port: 5432, host: 'localhost', password: '', database: 'sails_test' }
  end

  before do
    allow(instance).to receive(:say_info)
    allow(instance).to receive(:say_warning)
    allow(instance).to receive(:say_highlight)
    allow(instance).to receive(:run)
    allow(instance).to receive(:verbose?).and_return(false)
    allow(instance).to receive(:pretend?).and_return(false)
    allow(instance).to receive(:prompt_for_data_source_file).and_return('1')
    allow(instance).to receive(:downloads_path).and_return('/tmp/downloads')
    allow(instance).to receive(:backup_path).and_return('/tmp/backups')
    allow(Rails).to receive_message_chain(:application, :config_for).and_return(primary: db_config)
  end

  describe '#check_for_available_backups' do
    before { allow(instance).to receive(:say) }

    context 'when no backup files exist' do
      before { allow(instance).to receive(:prioritized_recent_backup_files).and_return([]) }

      it 'warns that none were found' do
        instance.check_for_available_backups
        expect(instance).to have_received(:say_warning).with('No backup files found.')
      end
    end

    context 'when backup files exist' do
      before do
        allow(instance).to receive(:prioritized_recent_backup_files)
                             .and_return(%w[primary_b.dump primary_a.dump])
      end

      it 'lists them numbered from 1, latest first' do
        instance.check_for_available_backups
        expect(instance).to have_received(:say).with(' (1) primary_b.dump').ordered
        expect(instance).to have_received(:say).with(' (2) primary_a.dump').ordered
      end
    end
  end

  describe '#select_backup_file_from_prioritized_list' do
    before do
      allow(instance).to receive(:prioritized_recent_backup_files)
                           .and_return(%w[primary_c.dump primary_b.dump])
    end

    it 'selects the file at the chosen position' do
      allow(instance).to receive(:prompt_for_data_source_file).and_return('2')
      instance.select_backup_file_from_prioritized_list
      expect(instance.data_source_file).to eq('primary_b.dump')
    end

    it 're-prompts after a position with no file behind it' do
      allow(instance).to receive(:prompt_for_data_source_file).and_return('3', '1')
      instance.select_backup_file_from_prioritized_list
      expect(instance).to have_received(:say_warning).with('Invalid selection. Please try again.')
      expect(instance.data_source_file).to eq('primary_c.dump')
    end

    context 'with --latest-backup' do
      let(:options) { { target:, latest_backup: true } }

      it 'takes the latest file without prompting' do
        instance.select_backup_file_from_prioritized_list
        expect(instance).not_to have_received(:prompt_for_data_source_file)
        expect(instance.data_source_file).to eq('primary_c.dump')
      end
    end

    context 'when there are no backup files' do
      before { allow(instance).to receive(:prioritized_recent_backup_files).and_return([]) }

      it 'raises instead of looping forever' do
        expect { instance.select_backup_file_from_prioritized_list }.to raise_error(StandardError)
      end
    end
  end

  describe '#copy_backup_file_to_mounted_volume' do
    it 'copies the selected backup to <target>_restore.dump in the downloads path' do
      instance.instance_variable_set(:@data_source_file, 'primary_20240601.dump')
      allow(FileUtils).to receive(:cp)
      instance.copy_backup_file_to_mounted_volume
      expect(FileUtils).to have_received(:cp).with(
        '/tmp/backups/primary_20240601.dump', '/tmp/downloads/primary_restore.dump',
        verbose: false, noop: false
      )
      expect(instance.restore_file).to eq('primary_restore.dump')
    end
  end

  describe '#restore_database_from_backup' do
    # Runnable#run joins its arguments with spaces and hands the string to a shell, so
    # the assertion is on the argv that shell would produce, not on run's arguments.
    let(:argv) do
      captured = nil
      allow(instance).to receive(:run) { |*args| captured = args }
      instance.restore_database_from_backup
      Shellwords.split(captured.join(' '))
    end

    before { instance.instance_variable_set(:@restore_file, 'primary_restore.dump') }

    it 'runs pg_restore against the target database' do
      expect(argv).to start_with('pg_restore')
      expect(argv).to include(
        '--username=user', '--host=localhost', '--port=5432', '--dbname=sails_test',
        '--no-password', '/tmp/downloads/primary_restore.dump'
      )
    end

    context 'when a connection value carries shell metacharacters' do
      let(:hostile) { "user'; touch /tmp/pwned; echo '" }

      before do
        hostile_config = db_config.merge(username: hostile)
        allow(Rails).to receive_message_chain(:application, :config_for).and_return(primary: hostile_config)
      end

      it 'passes the value as a single literal argument' do
        expect(argv).to include("--username=#{hostile}")
        expect(argv).not_to include('touch')
      end
    end
  end

  describe '#restore_database' do
    it 'returns correct db name for primary' do
      expect(instance.send(:restore_database)).to eq('sails_test')
    end

    context 'with target crm' do
      let(:target) { 'crm' }

      it 'returns correct db name for crm' do
        expect(instance.send(:restore_database)).to eq('twenty_crm_test')
      end
    end
  end

  describe '#prioritized_recent_backup_files', :time_sensitive do
    subject(:result) { instance.send(:prioritized_recent_backup_files) }

    let(:now) { Time.zone.local(2025, 1, 3, 4, 1, 0) }
    let(:target) { 'crm' }
    let(:format) { '%Y%m%d.%H%M%S%z' }
    let(:mock_backup_files) do
      times = [5, 10, 15, 20, 25].map { |d| d.minutes.ago }
      times.map { |time| "crm_(#{time.strftime(format)}).dump" }.shuffle
    end
    let(:expected_result) do
      %w[
        crm_(20250103.035600-0500).dump
        crm_(20250103.035100-0500).dump
        crm_(20250103.034600-0500).dump
      ]
    end

    before do
      allow(instance).to receive(:available_backup_files) { mock_backup_files }
    end

    around do |example|
      travel_to(now) { example.run }
    end

    it 'returns prioritized list of backup files' do
      is_expected.to eq(expected_result)
    end
  end
end
