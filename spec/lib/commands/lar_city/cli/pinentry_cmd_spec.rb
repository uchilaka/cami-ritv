# frozen_string_literal: true

require 'rails_helper'
require 'tmpdir'
require 'commands/lar_city/cli/pinentry_cmd'

RSpec.describe LarCity::CLI::PinentryCmd do
  subject(:command) { described_class.new([], options) }

  let(:tmp_dir) { Dir.mktmpdir('lar-250-') }
  let(:gnupg_home) { File.join(tmp_dir, 'gnupg') }
  let(:conf_path) { File.join(gnupg_home, 'gpg-agent.conf') }
  let(:program) do
    File.join(tmp_dir, 'pinentry-mac').tap do |path|
      File.write(path, "#!/bin/sh\n")
      File.chmod(0o755, path)
    end
  end
  let(:options) { { gnupg_home:, program: } }

  before do
    allow(command).to receive(:mac?).and_return(true)
    %i[say say_error say_info say_success say_warning say_highlight].each do |method|
      allow(command).to receive(method)
    end
  end

  after { FileUtils.remove_entry(tmp_dir) }

  describe '#setup' do
    context 'when gpg-agent.conf does not exist' do
      before { command.setup }

      it 'creates the file pointing pinentry-program at pinentry-mac' do
        expect(File.read(conf_path)).to eq("pinentry-program #{program}\n")
      end

      it 'creates the gnupg home with owner-only permissions' do
        expect(File.stat(gnupg_home).mode & 0o777).to eq(0o700)
      end

      it 'creates the conf file with owner-only permissions' do
        expect(File.stat(conf_path).mode & 0o777).to eq(0o600)
      end
    end

    context 'when gpg-agent.conf exists without a pinentry-program line' do
      before do
        FileUtils.mkdir_p(gnupg_home)
        File.write(conf_path, "default-cache-ttl 600\nmax-cache-ttl 7200")
        command.setup
      end

      it 'appends the line and keeps the other directives' do
        expect(File.read(conf_path)).to \
          eq("default-cache-ttl 600\nmax-cache-ttl 7200\npinentry-program #{program}\n")
      end
    end

    context 'when gpg-agent.conf already points at the program' do
      let(:original) { "default-cache-ttl 600\npinentry-program #{program}\n" }

      before do
        FileUtils.mkdir_p(gnupg_home)
        File.write(conf_path, original)
        command.setup
      end

      it 'leaves the file unchanged' do
        expect(File.read(conf_path)).to eq(original)
      end

      it 'says it is already configured' do
        expect(command).to have_received(:say_info).with(%r{already configured})
      end
    end

    context 'when gpg-agent.conf points at a different program' do
      let(:original) { "default-cache-ttl 600\npinentry-program /usr/bin/pinentry-curses\nmax-cache-ttl 7200\n" }

      before do
        FileUtils.mkdir_p(gnupg_home)
        File.write(conf_path, original)
      end

      it 'leaves the file unchanged without --force' do
        command.setup
        expect(File.read(conf_path)).to eq(original)
        expect(command).to have_received(:say_warning).with(%r{/usr/bin/pinentry-curses})
      end

      context 'with --force' do
        let(:options) { { gnupg_home:, program:, force: true } }

        it 'replaces only the pinentry-program line' do
          command.setup
          expect(File.read(conf_path)).to \
            eq("default-cache-ttl 600\npinentry-program #{program}\nmax-cache-ttl 7200\n")
        end
      end
    end

    context 'with --dry-run' do
      let(:options) { { gnupg_home:, program:, dry_run: true } }

      it 'writes nothing' do
        command.setup
        expect(File.exist?(gnupg_home)).to be(false)
      end
    end

    context 'when pinentry-mac is not installed' do
      let(:options) { { gnupg_home:, program: File.join(tmp_dir, 'missing-pinentry') } }

      it 'reports the brew install hint and writes nothing' do
        expect { command.setup }.to raise_error(Thor::Error, %r{brew install pinentry-mac})
        expect(File.exist?(conf_path)).to be(false)
      end
    end

    context 'when --program is a directory' do
      let(:options) { { gnupg_home:, program: tmp_dir } }

      it 'refuses and writes nothing' do
        expect { command.setup }.to raise_error(Thor::Error, %r{brew install pinentry-mac})
        expect(File.exist?(conf_path)).to be(false)
      end
    end

    context 'when --program is a relative path' do
      let(:options) { { gnupg_home:, program: 'pinentry-mac' } }

      it 'refuses, since a relative path would resolve differently for gpg-agent' do
        expect { command.setup }.to raise_error(Thor::Error, %r{absolute path})
        expect(File.exist?(conf_path)).to be(false)
      end
    end

    # A newline in the value would let a second gpg-agent directive into the file.
    context 'when --program contains a newline' do
      let(:program) do
        File.join(tmp_dir, "pinentry\nscdaemon-program x").tap do |path|
          File.write(path, "#!/bin/sh\n")
          File.chmod(0o755, path)
        end
      end

      it 'refuses and writes nothing' do
        expect { command.setup }.to raise_error(Thor::Error, %r{line break})
        expect(File.exist?(conf_path)).to be(false)
      end
    end

    context 'when gpg-agent.conf is a directory' do
      before { FileUtils.mkdir_p(conf_path) }

      it 'raises a Thor::Error instead of a stack trace' do
        expect { command.setup }.to raise_error(Thor::Error, %r{is a directory})
      end
    end

    context 'when the gnupg home already exists and is readable by others' do
      before do
        FileUtils.mkdir_p(gnupg_home)
        File.chmod(0o755, gnupg_home)
        command.setup
      end

      it 'warns about the permissions' do
        expect(command).to have_received(:say_warning).with(%r{chmod 700})
      end

      it 'leaves the directory mode for the user to change' do
        expect(File.stat(gnupg_home).mode & 0o777).to eq(0o755)
      end
    end

    context 'when gpg-agent.conf is a symlink' do
      let(:target) { File.join(tmp_dir, 'dotfiles-gpg-agent.conf') }

      before do
        File.write(target, "default-cache-ttl 600\n")
        FileUtils.mkdir_p(gnupg_home)
        File.symlink(target, conf_path)
        command.setup
      end

      it 'keeps the symlink and updates its target' do
        expect(File.symlink?(conf_path)).to be(true)
        expect(File.read(target)).to eq("default-cache-ttl 600\npinentry-program #{program}\n")
      end
    end

    context 'when not on macOS' do
      before { allow(command).to receive(:mac?).and_return(false) }

      it 'refuses and writes nothing' do
        expect { command.setup }.to raise_error(Thor::Error, %r{macOS})
        expect(File.exist?(conf_path)).to be(false)
      end
    end
  end

  describe 'registration' do
    it 'is mounted under `services pinentry`' do
      expect(LarCity::CLI::ServicesCmd.subcommand_classes['pinentry']).to eq(described_class)
    end
  end
end
