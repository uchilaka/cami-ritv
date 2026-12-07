# frozen_string_literal: true

require 'open3'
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
        unless File.executable?(program)
          raise Thor::Error, I18n.t('commands.services.pinentry.setup.program_missing_msg', program:)
        end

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

        # gpg refuses a GNUPGHOME readable by others, and the conf can hold cache settings
        # the user would not want shared, so both are created owner-only.
        def write_conf(content)
          FileUtils.mkdir_p(gnupg_home, mode: 0o700)
          File.write(conf_path, content)
          File.chmod(0o600, conf_path)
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
