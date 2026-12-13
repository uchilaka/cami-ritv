# frozen_string_literal: true

require 'lar_city/base_cmd'
require 'yaml'

module LarCity
  module CLI
    class SecretsCmd < LarCity::BaseCmd
      namespace 'secrets'

      no_commands do
        include EnvHelpers
        include VaultHelpers
      end

      desc 'gpg-keys', 'List GPG keys in the system'
      def gpg_keys
        run 'gpg --list-secret-keys --keyid-format LONG'
      end

      desc 'edit', 'Manage the secrets in the environment credentials file'
      option :editor,
             type: :string,
             aliases: '--ide',
             desc: 'Editor to use',
             enum: %w[nano code rubymine],
             default: 'rubymine',
             required: true
      def edit
        executable = Rails.root.join('bin', 'rails')
        run "EDITOR=\"#{editor} --wait\"",
            "bundle exec #{executable} credentials:edit",
            "--environment=#{detected_environment}"
      end

      # TODO: Add interactive :history command to peek into backup credential files
      desc 'backup', 'Backup an environment credentials file'
      long_desc <<~DESC
        Backup an environment credentials file. The backup file is saved
        in the config/credentials directory.

        This command supports the --environment option to specify the
        environment credentials file to backup. These files will also be
        saved with a timestamp in the filename and ignored when committing
        changes to source control.
      DESC
      option :git_crypt,
             type: :boolean,
             default: false
      def backup
        if options[:git_crypt]
          source_file = Rails.root.join('.git', 'git-crypt', 'keys', 'default').to_s
          secrets_path = Rails.root.join('config', 'secrets', timestamp).to_s
          backup_file = "#{secrets_path}/git-crypt.key"
          if File.exist?(source_file)
            say "Found git-crypt key at #{source_file}", Color::GREEN
            say "Backing up git-crypt key to #{backup_file}", Color::YELLOW
            FileUtils.mkdir_p(secrets_path, verbose: verbose?) unless dry_run?
            FileUtils.cp(source_file, backup_file, verbose: verbose?) unless dry_run?
          else
            warning_msg = <<~MSG
              *************************************************************************
              *********** WARNING: No git-crypt key found in this repository **********
              *************************************************************************
            MSG
            say warning_msg, Color::RED
            no_secret_file_msg = <<~MSG
              Location(s) checked for git-crypt key:
               |- #{source_file}

              To backup the git-crypt key, you must have initialized git-crypt.
              Run `git-crypt unlock /path/to/key` to initialize git-crypt. Check out
              the git-crypt documentation for more information:
              https://github.com/AGWA/git-crypt.

              To access shared secrets in this repository, you will need to be added
              to the git-crypt keychain. This will require setting up a GPG key against
              your GitHub account. Check out this guide for more information:
              https://bit.ly/gh-new-gpg-key

              Contact your Team Lead or a Staff Engineer for assistance.
            MSG
            say no_secret_file_msg
          end
        else
          backup_file = Rails.root.join('config', 'credentials', "#{detected_environment}--#{timestamp}.yml.enc")
          FileUtils.cp(credentials_file, backup_file, verbose: verbose?) unless dry_run?

          backup_msg = []
          backup_msg << '(Dry-run)' if dry_run?
          backup_msg << "Backed up #{credentials_file} to #{backup_file}"
          say backup_msg.join(' '), Color::GREEN
        end
      end

      desc 'print_key', 'Print the contents of an input key file as a string'
      long_desc <<~DESC
        Print the contents of an input key file as a string. This is useful for copying the contents of a key file.

        Example:
          $ bin/thor lx-cli:secrets:print_key --key-file ~/.ssh/id_rsa
      DESC
      option :keyfile,
             type: :string,
             aliases: %w[-i --key-file],
             desc: 'Key file to print',
             required: true
      def print_key
        file_name = options[:keyfile].gsub(/^~/, Dir.home)

        unless File.exist?(file_name)
          raise ActiveStorage::FileNotFoundError,
                "Key file not found: #{file_name}"
        end

        key_data = File.read(file_name)
        puts key_data.dump
      rescue ActiveStorage::FileNotFoundError => error
        puts error
      end

      desc 'list-vault-items', 'List secrets vault items'
      def list_vault_items
        require_authenticated_vault_connection!

        say_debug "Fetching list of vault items from Proton Vault share with ID: #{vault_share_id}"
        run 'pass-cli item list', "--share-id #{vault_share_id}"
      end

      desc 'list-vault-vars', 'List secrets vault variables'
      def list_vault_vars
        require_authenticated_vault_connection!

        say_debug "Fetching list of vault variables from Proton Vault share with ID: #{vault_share_id}"
        params_by_section = env_content_from_source_item_data(structured: true)
        # Convert params JSON data to YAML using YAML library for better readability in CLI output
        yaml_output = YAML.dump(params_by_section)
        say_info yaml_output
      end

      desc 'promote', 'Promote secrets to a higher environment (e.g. from staging to production)'
      define_vault_store_option self, name: :src, required: true, default: Rails.env.to_s
      define_vault_store_option self, name: :dest, required: true, default: 'fly.io'
      def promote
        require_authenticated_vault_connection!

        unless options[:dest] == 'fly.io'
          raise Errors::Unsupported, "Unsupported destination vault store: #{options[:dest]}"
        end

        unless %w[lab staging].include?(options[:src])
          raise Errors::Unsupported, "Unsupported source vault store: #{options[:src]}"
        end

        with_interruption_rescue do
          secrets_to_promote = []
          params_by_section = env_content_from_source_item_data(structured: true)
          (params_by_section || {}).entries.each do |section_name, dataset|
            say_debug "Section: #{section_name}"
            _header, params = dataset.values_at :header, :params
            params.each do |(key, value)|
              confirmation_msg =
                I18n.t(
                  'commands.secrets.promote.confirmation_message',
                  secret_key: key,
                  secret_value: partially_masked_secret(value),
                  src: options[:src],
                  dest: options[:dest]
                )
              confirm_execution confirmation_msg do
                secrets_to_promote << [key, value]
              end
            end
          end

          if secrets_to_promote.blank?
            say_info "No secrets selected for promotion from #{options[:src]} to #{options[:dest]}. Exiting without making changes."
          else
            say_info "Promoting #{secrets_to_promote.size} secrets from #{options[:src]} to #{options[:dest]}..."
            secrets_data = secrets_to_promote.map { |(key, value)| "#{key}=\"#{value}\"" }
            # Promoting to Fly.io
            run 'fly secrets set',
                '--stage --detach',
                "--app=#{fly_credentials!.app_name}",
                "--access-token=\"#{fly_credentials!.deploy_token}\"",
                *secrets_data
          end
        end
      end

      desc 'migrate', 'Migrate secret(s) to other environments'
      define_vault_store_option self, name: :src, required: true
      define_vault_store_option self, name: :dest, required: true
      def migrate
        raise NotImplementedError, "You must implement #{self.class}##{__method__}"
      end

      private

      def fly_credentials!
        Rails.application.credentials.fly_io!
      end

      def timestamp(style: :url_safe)
        case style
        when :url_safe
          Time.now.strftime('%Y-%m-%dT%H%M%S')
        else
          Time.now.iso8601
        end
      end

      # def rubymine?
      #   system('which rubymine')
      # end
      #
      # def vscode?
      #   system('which code')
      # end

      def credentials_file
        Rails.root.join('config', 'credentials', "#{detected_environment}.yml.enc")
      end

      # def editor
      #   @editor ||= selected_or_default_editor
      # end
      #
      # def detected_editor
      #   @detected_editor ||=
      #     if rubymine?
      #       'rubymine'
      #     else
      #       vscode? ? 'code' : nil
      #     end
      # end
      #
      # def selected_or_default_editor
      #   options[:editor] || ENV.fetch('EDITOR', detected_editor)
      # end
    end
  end
end
