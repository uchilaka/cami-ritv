# frozen_string_literal: true

require 'open3'
require 'securerandom'
require_relative 'base_cmd'

module LarCity
  module CLI
    # Configures gpg-agent to prompt for passphrases with pinentry-mac, following the caveat
    # printed by `brew info pinentry-mac`. Mounted as `lx-cli services pinentry`.
    class PinentryCmd < BaseCmd
      namespace 'pinentry'

      no_commands do
        include ControlFlowHelpers
      end

      option :gnupg_home,
             type: :string,
             desc: I18n.t('commands.services.pinentry.setup.options.gnupg_home.short_desc')
      option :program,
             type: :string,
             desc: I18n.t('commands.services.pinentry.setup.options.program.short_desc')
      define_force_option self, desc: I18n.t('commands.services.pinentry.setup.options.force.short_desc')
      desc 'setup', I18n.t('commands.services.pinentry.setup.short_desc')
      long_desc I18n.t('commands.services.pinentry.setup.long_desc')
      def setup
        raise Thor::Error, I18n.t('commands.services.pinentry.setup.unsupported_os_msg') unless mac?

        validate_program!
        if File.directory?(conf_path)
          raise Thor::Error, I18n.t('commands.services.pinentry.setup.conf_is_directory_msg', conf_path:)
        end

        warn_if_gnupg_home_is_shared
        current = File.exist?(conf_path) ? File.read(conf_path) : nil
        configured = current&.lines&.find { |line| pinentry_directive?(line) }&.split(%r{\s+}, 2)&.last&.strip

        if configured == program
          say_info I18n.t('commands.services.pinentry.setup.already_configured_msg', conf_path:, program:)
          return
        end

        if configured.present? && !options[:force]
          say_warning I18n.t('commands.services.pinentry.setup.conflict_msg', conf_path:, configured:)
          return
        end

        say_highlight "Writing pinentry-program #{program} to #{conf_path}"
        write_conf(updated_conf(current)) unless dry_run?
        say_success I18n.t('commands.services.pinentry.setup.completed_msg', conf_path:)
      end

      no_commands do
        private

        def updated_conf(current)
          directive = "pinentry-program #{program}\n"
          return directive if current.blank?

          if current.lines.any? { |line| pinentry_directive?(line) }
            # Replace in place so the directive keeps its position among the user's settings.
            current.lines.map { |line| pinentry_directive?(line) ? directive : line }.join
          else
            current.end_with?("\n") ? "#{current}#{directive}" : "#{current}\n#{directive}"
          end
        end

        # The value lands verbatim on one line of gpg-agent.conf, which gpg-agent reads
        # relative to its own working directory, so it must be a single-line absolute path
        # to a real executable file.
        def validate_program!
          if program.match?(%r{[\r\n]})
            raise Thor::Error, I18n.t('commands.services.pinentry.setup.program_line_break_msg')
          end
          unless program.start_with?('/')
            raise Thor::Error, I18n.t('commands.services.pinentry.setup.program_not_absolute_msg', program:)
          end
          return if File.file?(program) && File.executable?(program)

          raise Thor::Error, I18n.t('commands.services.pinentry.setup.program_missing_msg', program:)
        end

        # gpg warns about a GNUPGHOME that others can read. Only warn here: changing the
        # mode of a directory this command did not create is the user's call.
        def warn_if_gnupg_home_is_shared
          return unless File.directory?(gnupg_home)
          return if File.stat(gnupg_home).mode.nobits?(0o077)

          say_warning I18n.t('commands.services.pinentry.setup.shared_gnupg_home_msg', gnupg_home:)
        end

        # The conf can hold cache settings the user would not want shared, so a new GnuPG
        # home and conf are created owner-only. The content goes to a temp file created at
        # 0600 and is renamed over the conf, so an interrupted write never truncates the
        # user's existing directives. A symlinked conf (e.g. managed by stow) is resolved
        # first so the rename replaces its target rather than the link.
        def write_conf(content)
          unless File.directory?(gnupg_home)
            FileUtils.mkdir_p(File.dirname(gnupg_home))
            Dir.mkdir(gnupg_home, 0o700)
          end
          destination = File.symlink?(conf_path) ? File.realpath(conf_path) : conf_path
          temp_path = "#{destination}.#{Process.pid}.#{SecureRandom.hex(4)}.tmp"
          File.open(temp_path, File::WRONLY | File::CREAT | File::EXCL, 0o600) { |file| file.write(content) }
          File.rename(temp_path, destination)
        ensure
          FileUtils.rm_f(temp_path) if temp_path
        end

        def pinentry_directive?(line)
          line.strip.split(%r{\s+}, 2).first == 'pinentry-program'
        end

        def conf_path
          File.join(gnupg_home, 'gpg-agent.conf')
        end

        def gnupg_home
          @gnupg_home ||= File.expand_path(options[:gnupg_home].presence || ENV['GNUPGHOME'].presence || '~/.gnupg')
        end

        # The Homebrew prefix is /opt/homebrew on Apple silicon and /usr/local on Intel,
        # so ask brew rather than hard-coding the path from the caveat.
        def program
          @program ||= options[:program].presence || File.join(homebrew_prefix, 'bin', 'pinentry-mac')
        end

        def homebrew_prefix
          stdout, status = Open3.capture2('brew', '--prefix')
          status.success? ? stdout.strip : '/opt/homebrew'
        rescue Errno::ENOENT
          '/opt/homebrew'
        end
      end
    end
  end
end
