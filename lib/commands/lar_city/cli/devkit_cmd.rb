# frozen_string_literal: true

require_relative 'base_cmd'
require 'uri'

module LarCity
  module CLI
    class DevkitCmd < BaseCmd
      no_commands do
        include ControlFlowHelpers
        include GitOpsHelpers
        include IntegrationHelpers
      end

      namespace 'devkit'

      define_force_option(
        self,
        class_option: false,
        desc: 'Force an upsert operation on any matching webhook (by vendor)'
      )
      option :vendor,
             desc: 'The vendor to use for the devkit',
             type: :string,
             aliases: '-s',
             enum: %w[zoho notion],
             required: true
      option :dataset,
             desc: 'The vendor dataset serviced by the webhook (if applicable)',
             type: :string,
             enum: %w[deal vendor product]
      desc 'setup_webhooks', 'Setup webhooks for the project'
      def setup_webhooks
        if Rails.env.test? && !debug?
          say_highlight('🚫 Skipping webhook setup in test environment')
          return
        end

        with_optional_pretend_safety do
          case options[:vendor]
          when 'notion'
            integration_id, verification_token, deal_database_id, vendor_database_id =
              Rails.application.credentials.notion&.values_at :integration_id,
                                                              :verification_token,
                                                              :deal_database_id,
                                                              :vendor_database_id
            dashboard_url = "https://www.notion.so/profile/integrations/internal/#{integration_id}"
            records_index_workflow_name = Notion::Deals::DownloadLatestWorkflow.name
            record_download_workflow_name = Notion::Deals::DownloadWorkflow.name
            ::Webhook.transaction do
              webhook =
                ::Webhook
                  .find_or_initialize_by(
                    slug: options[:vendor],
                    dataset: options[:dataset],
                    verification_token:
                  )
              upserts = {
                integration_id:,
                deal_database_id:,
                vendor_database_id:,
                dashboard_url:,
                records_index_workflow_name:,
                record_download_workflow_name:,
              }.compact

              if verbose?
                if webhook.persisted?
                  ap webhook, options: { indent: 2 }
                  say "⏳️ Updating webhook '#{webhook.slug}'", :magenta
                else
                  say "⏳️ Setting up webhook '#{options[:vendor]}'", :yellow
                end
                ap upserts, options: { indent: 2 }
              end

              if webhook.new_record? || force?
                webhook.data = upserts.compact
                if webhook.changed?
                  webhook.save!
                  say "⚡ Webhook for #{options[:vendor]} has been set up successfully.", :green
                else
                  say "💅🏾 Webhook for #{options[:vendor]} is already set up and no changes were made.", :cyan
                end
              else
                webhook.set_on_data(**upserts)
                # updates.each { |k, v| webhook.send(:"#{k}=", v) if webhook.respond_to?("#{k}=") }
                if webhook.changed?
                  webhook.save!
                  say "⚡ Webhook for #{options[:vendor]} has been updated successfully.", :green
                else
                  say "💅🏾 Webhook for #{options[:vendor]} is already up to date.", :cyan
                end
              end
              raise ActiveRecord::Rollback if dry_run?
            end
          when 'zoho'
            raise NotImplementedError
          else
            raise ArgumentError, "Unsupported vendor: #{options[:vendor]}"
          end
        end
      end

      desc 'yeet_deploy', 'Shove the current code to production'
      long_desc <<-LONGDESC
        🚧 @TODO: This command should be moved to a separate namespace (e.g. `deploy:yeet`)
        and should require additional confirmation steps to prevent accidental usage.

        🚨 WARNING: This command forcefully deploys the current code to production
        without any checks or confirmations.

        This deployment pipeline operates via the releases/production branch and a deploy
        hook configured in the repository settings on the hosting platform.

        This deployment method is highly discouraged for regular use and should only
        be used in emergency situations where immediate action is required to resolve
        critical issues.
      LONGDESC
      def yeet_deploy
        # Check to make sure current branch is clean (no dangling changes)
        with_interruption_rescue do
          # status_output = `git status --porcelain`.strip
          # unless status_output.blank?
          #   raise 'Current branch has uncommitted changes. Please commit or stash them before deploying.'
          # end
          block_deployment_on_uncommitted_changes!

          run 'git pull --ff', inline: true
          run 'git push', inline: true

          @selected_branch = "releases/#{detected_environment}"
          # if current_branch == selected_branch
          #   raise 'You are already on the releases/production branch. Please switch to another branch before deploying.'
          # end
          block_deployment_on_same_branch!
          block_deployment_on_release_branches!

          # Merge the current branch into the target releases/* branch
          checkout_cmd = "git checkout #{selected_branch}"

          success = run checkout_cmd, inline: true, mock_return: true
          raise "Failed to checkout #{selected_branch} branch." unless success

          run 'git pull --ff', inline: true
          commit_msg = <<~COMMIT_MSG
            Merging #{current_branch} into #{selected_branch} for emergency deploy
          COMMIT_MSG
          merge_cmd = "git merge --no-ff #{current_branch} -m \"#{commit_msg.strip}\""
          run merge_cmd, inline: true

          deploy_cmd = ['git push origin', "HEAD:#{selected_branch}"]
          success = run(*deploy_cmd, inline: true, mock_return: true)
          raise 'Deployment failed. Please check the output above for details.' unless success || pretend?

          # Use curl to trigger the deploy hook if one is configured
          env_name = ['app_deploy', detected_environment, 'hook_url'].join('_').upcase
          deploy_hook_url = ENV.fetch(env_name, nil)

          # Validate deploy_hook_url is a valid URL using Rails URI parsing
          if deploy_hook_url.present?
            begin
              uri = URI.parse(deploy_hook_url)
              unless uri.is_a?(URI::HTTP) || uri.is_a?(URI::HTTPS)
                raise URI::InvalidURIError, "Invalid URL scheme: #{uri.scheme}"
              end
            rescue URI::InvalidURIError => e
              say_warning <<~MSG
                ⚠️ The deploy hook URL configured in #{env_name} is invalid: #{e.message}.
                Please ensure that the URL is correct and try again.
              MSG
              deploy_hook_url = nil
            end
          end

          result =
            if deploy_hook_url.present?
              curl_cmd = "curl -X POST #{deploy_hook_url}"
              # Extract domain name from deploy hook URL for logging
              uri = URI.parse(deploy_hook_url)
              if pretend?
                say_highlight "Pretending to execute deployment via #{uri.host}..."
                true
              else
                say_info "Triggering deployment via #{uri.host}..."
                run curl_cmd, inline: true
              end
            else
              say_warning <<~MSG
                ⚠️ No deploy hook URL configured. Please ensure that the deployment \
                process is triggered manually if required.
              MSG
              true if pretend?
            end
          say_success "🚀 Code has been forcefully deployed to #{selected_branch}." if result
        ensure
          # Switch back to the original working branch
          run "git switch #{current_branch}", inline: true
        end
      end

      option :interactive,
             type: :boolean,
             aliases: '-i',
             desc: 'Run in interactive mode',
             default: true
      option :branch_name,
             type: :string,
             aliases: %w[-b --branch],
             desc: 'The name of the branch to create'
      option :output,
             type: :string,
             aliases: '-o',
             enum: %w[inline web],
             default: 'web',
             required: true
      desc 'peek', 'Check for branches with PRs available for review'
      def peek
        if interactive?
          say "Enter 'Ctrl + C' to quit at any time.", :cyan
          puts
          until (pr_number = check_or_prompt_for_branch_to_review)
            @selected_branch = prompt_for_branch_selection('Check another branch?')
          end
        else
          pr_number = check_or_prompt_for_branch_to_review
        end
        say "PR number: #{pr_number}", :green

        case options[:output]
        when 'web'
          run "gh pr view #{pr_number} --web", inline: true
        else
          run "gh pr view #{pr_number}", inline: true
        end
      rescue SystemExit, Interrupt => e
        say "\nTask interrupted.", :red
        exit(1) unless verbose?
        raise e
      rescue StandardError => e
        say "An error occurred: #{e.message}", :red
        exit(1) unless verbose?
        raise e
      end

      desc 'swaggerize', I18n.t('commands.devkit.swaggerize.short_desc')
      long_desc I18n.t('commands.devkit.swaggerize.long_desc')
      def swaggerize
        cmd = 'bundle exec rails rswag'
        if verbose?
          puts <<~CMD
            Executing#{dry_run? ? ' (dry-run)' : ''}: #{cmd}
          CMD
        end

        return if dry_run?

        ClimateControl.modify RAILS_ENV: 'test' do
          run cmd, inline: true
        end
      end

      # Copy, deliberately, rather than symlink.
      #
      # RubyMine rewrites a run configuration on save and stamps it with `<module name="...">`
      # -- the name of whatever directory the project happens to live in. The tracked configs
      # already show the drift: `cami` in nine of them, `cami-ritv` in two. A symlink into
      # .ide-configs would send that churn straight into version control, and in a worktree it
      # would write the worktree's directory name.
      #
      # Copying keeps RubyMine's edits inside .idea, which is gitignored. Sharing a change is
      # then a deliberate act: edit the file in .ide-configs and re-run this.
      define_force_option(
        self,
        class_option: false,
        desc: 'Overwrite run configurations that already exist in .idea/runConfigurations'
      )
      desc 'ide-configs', 'Install the tracked run configurations into the IDE default location'
      def ide_configs
        source_dir = Rails.root.join('.ide-configs')
        target_dir = Rails.root.join('.idea/runConfigurations')

        configs = Dir.glob(source_dir.join('*.run.xml'))
        if configs.empty?
          say_error "No run configurations found in #{source_dir}"
          return
        end

        FileUtils.mkdir_p(target_dir, verbose: verbose?, noop: dry_run?)

        installed = 0
        skipped = 0
        configs.each do |source|
          target = target_dir.join(File.basename(source))

          if target.exist? && !force?
            say_info "Keeping your local #{File.basename(source)} (--force to overwrite)"
            skipped += 1
            next
          end

          FileUtils.cp(source, target, verbose: verbose?, noop: dry_run?)
          installed += 1
        end

        say_success "Installed #{installed} run configuration(s) into .idea/runConfigurations" if installed.positive?
        say_info "Left #{skipped} local configuration(s) alone" if skipped.positive?
      end

      desc 'logs', 'Show the logs for the project'
      def logs
        raise Errors::UnsupportedOSError, 'Unsupported OS' unless mac?

        cmd = "open --url #{log_stream_url}"
        if verbose?
          puts <<~CMD
            Executing#{dry_run? ? ' (dry-run)' : ''}: #{cmd}
          CMD
        end
        run cmd unless dry_run?
      end

      desc 'check-blueprint', I18n.t('commands.devkit.check_blueprint.short_desc')
      long_desc I18n.t('commands.devkit.check_blueprint.long_desc')
      # @deprecated use `lx-cli blueprint:check` command instead
      def check_blueprint
        blueprint_config = Rails.root.join('render.yaml')
        require_render_cli!

        run(
          'render blueprints validate',
          "--workspace #{ENV.fetch('RENDER_WORKSPACE_ID')}",
          blueprint_config
        ) { |line| say_info line }
      end

      define_platform_option self,
                             class_option: false,
                             desc: 'The platform to get the blueprint for (currently only supported for DigitalOcean)'
      desc 'get-blueprint', I18n.t('commands.devkit.get_blueprint.short_desc')
      long_desc I18n.t('commands.devkit.get_blueprint.long_desc')
      # @deprecated Use `lx-cli blueprint:get` command instead
      def get_blueprint
        unless options[:platform] == 'digitalocean'
          raise NotImplementedError, <<~MSG
            The get-blueprint command is currently only implemented for the DigitalOcean platform.
          MSG
        end
        require_doctl_cli!
        app_id = DigitalOcean::Utils.app_id!
        access_token = DigitalOcean::Utils.access_token!
        codegen_cmd = ['doctl apps spec get', app_id, "--access-token #{access_token}", '--format yaml']
        codegen_cmd << '--verbose' if verbose?
        yaml_content = run(*codegen_cmd, eval: true)
        yaml_template = File.read(Rails.root.join('config', 'app.yaml.erb'))
        yaml_output = ERB.new(yaml_template).result(binding)
        output_file =
          if Rails.env.production?
            Rails.root.join('app.yaml')
          else
            Rails.root.join("app.#{detected_environment}.yaml")
          end
        status = pretend? ? 1 : File.write(output_file, yaml_output)
        if status.positive?
          say_success "Generated blueprint has been written to #{output_file}"
        else
          say_warning "Failed to write generated blueprint to #{output_file}"
        end
        say_debug yaml_output
      end

      define_platform_option self,
                             class_option: false,
                             desc: 'The platform to build the blueprint for (currently only supported for DigitalOcean)'
      desc 'build', 'Build the project blueprint locally'
      def build
        unless options[:platform] == 'digitalocean'
          raise NotImplementedError, <<~MSG
            The build command is currently only implemented for the DigitalOcean platform.
          MSG
        end

        require_doctl_cli!

        app_id = DigitalOcean::Utils.app_id!
        access_token = DigitalOcean::Utils.access_token!
        run(
          'doctl apps dev build',
          "--access-token #{access_token}",
          "--app #{app_id}"
        ) do |line|
          say_debug line
        end
      end

      no_commands do
        def check_or_prompt_for_branch_to_review
          say "Checking branch status for #{selected_branch}...", :yellow
          check_pr_cmd = "gh pr list --head #{selected_branch} --json number -q '.[].number'"
          if dry_run?
            get_pr_number_cmd = <<~CMD
              Executing#{dry_run? ? ' (dry-run)' : ''}: #{check_pr_cmd}
            CMD
            say(get_pr_number_cmd, :magenta)
            return
          end
          output = `#{check_pr_cmd}`.strip
          # TODO: Support "q" to quit (also show "Ctrl + C" to quit message)
          pr_number = output.to_i

          if pr_number.zero?
            say "🙅🏾‍♂️ No PR found for branch #{selected_branch}.", :red
            puts
            prompt_to_delete_branch(selected_branch) if interactive?
            return
          end

          pr_number
        end

        def prompt_to_delete_branch(branch)
          input = ask("⚠️ Delete the #{branch} branch (ONLY CONTINUE IF YOU'RE SURE)? (y/n)").chomp

          if input.casecmp('n').zero?
            puts
            return
          end

          if %w[master main].include?(branch)
            say "Branch #{branch} wasn't deleted (should be protected).", :red
            puts
            return
          end

          if run("git branch --delete #{selected_branch}", inline: true)
            say "Branch #{branch} deleted.", :green
            @selected_branch = nil
            @branches = nil
          else
            say "Branch #{branch} could not be deleted.", :red
          end

          puts
        end

        def prompt_for_branch_selection(context_msg = nil)
          if @branches.nil?
            say output_available_branches(context_msg)
          else
            say context_msg || 'Select a branch:'
          end
          puts
          input = ask('👉🏾 Enter the number of the branch to review:').chomp
          return current_branch_tuple.last if input.blank?

          available_branch_numbers = branches.map(&:first).map { |i| (i + 1).to_s }
          raise ArgumentError, 'Invalid branch number' unless available_branch_numbers.include?(input)

          # The user input is 1-based, but the array is 0-based
          branches[input.to_i - 1].last
        end

        def output_available_branches(branch_list_hr)
          branch_list_hr ||= "Available #{'branch'.pluralize(branches.size)}:"
          <<~PROMPT_MSG
            #{branch_list_hr}
            #{'=' * branch_list_hr.size}
            #{branches.map { |i, b| "#{i + 1}. #{is_current_branch_phrase(b)}#{b}" }.join("\n")}
          PROMPT_MSG
        end

        def is_current_branch_phrase(branch)
          if branch == current_branch
            '* '
          else
            ''
          end
        end
      end

      no_commands do
        def check_or_prompt_for_branch_to_review
          say "Checking branch status for #{selected_branch}...", :yellow
          check_pr_cmd = "gh pr list --head #{selected_branch} --json number -q '.[].number'"
          if dry_run?
            get_pr_number_cmd = <<~CMD
              Executing#{dry_run? ? ' (dry-run)' : ''}: #{check_pr_cmd}
            CMD
            say(get_pr_number_cmd, :magenta)
            return
          end
          output = `#{check_pr_cmd}`.strip
          # TODO: Support "q" to quit (also show "Ctrl + C" to quit message)
          pr_number = output.to_i

          if pr_number.zero?
            say "🙅🏾‍♂️ No PR found for branch #{selected_branch}.", :red
            puts
            prompt_to_delete_branch(selected_branch) if interactive?
            return
          end

          pr_number
        end

        def prompt_to_delete_branch(branch)
          # LAR-190: "no PR" doesn't mean "nothing to lose". Only offer the
          # delete when the branch matches origin/<branch>, so unpushed
          # commits can't be thrown away from this prompt.
          unless branch_in_sync_with_remote?(branch)
            say "Not offering to delete #{branch}: it isn't in sync with origin/#{branch} " \
                '(it has unpushed commits, is behind, or was never pushed).', :yellow
            puts
            return
          end

          input = ask("⚠️ Delete the #{branch} branch (ONLY CONTINUE IF YOU'RE SURE)? (y/n)").chomp

          if input.casecmp('n').zero?
            puts
            return
          end

          if %w[master main].include?(branch)
            say "Branch #{branch} wasn't deleted (should be protected).", :red
            puts
            return
          end

          if run("git branch --delete #{selected_branch}", inline: true)
            say "Branch #{branch} deleted.", :green
            @selected_branch = nil
            @branches = nil
          else
            say "Branch #{branch} could not be deleted.", :red
          end

          puts
        end

        def prompt_for_branch_selection(context_msg = nil)
          if @branches.nil?
            say output_available_branches(context_msg)
          else
            say context_msg || 'Select a branch:'
          end
          puts
          input = ask('👉🏾 Enter the number of the branch to review:').chomp
          return current_branch_tuple.second if input.blank?

          branch_number = branches.map(&:first).map { |i| (i + 1).to_s }
          raise ArgumentError, 'Invalid branch number' unless branch_number.include?(input)

          # The user input is 1-based, but the array is 0-based
          branches[input.to_i - 1].second
        end

        def output_available_branches(branch_list_hr)
          branch_list_hr ||= "Available #{'branch'.pluralize(branches.size)}:"
          <<~PROMPT_MSG
            #{branch_list_hr}
            #{'=' * branch_list_hr.size}
            #{branches.map { |i, b, _opts| "#{i + 1}. #{is_current_branch_phrase(b)}#{b}" }.join("\n")}
          PROMPT_MSG
        end

        def is_current_branch_phrase(branch)
          if branch == current_branch
            '* '
          else
            ''
          end
        end
      end

      private

      def block_deployment_on_release_branches!
        return unless current_branch.start_with?('releases/')

        raise Errors::Forbidden, <<~MSG
          🙅🏾‍♂️ Deployment operations are blocked on release branches (current branch: #{current_branch}).
          Please switch to a non-release branch to proceed.
        MSG
      end

      def block_deployment_on_same_branch!
        return if selected_branch != current_branch

        raise Errors::Forbidden, <<~MSG
          🙅🏾‍♂️ Deployment operations are blocked on the current branch (#{current_branch}).
          Please switch to a different branch to proceed.
        MSG
      end

      def block_deployment_on_uncommitted_changes!
        status_output = `git status --porcelain`.strip
        return if status_output.blank?

        raise Errors::Forbidden, <<~MSG
          🙅🏾‍♂️ Deployment operations are blocked due to uncommitted changes in the current branch (#{current_branch}).
          Please commit or stash your changes before proceeding.
        MSG
      end

      def interactive?
        options[:interactive]
      end

      def selected_branch
        @selected_branch ||=
          if @selected_branch.blank?
            branch_name = options[:branch_name]
            branch_name ||= prompt_for_branch_selection
            branch_name
          end
      end

      def current_branch_tuple
        @current_branch_tuple ||= branches.find { |_, b| b == current_branch }
      end

      def log_stream_url
        team_id, source_id = Rails.application.credentials.betterstack.values_at :team_id, :source_id
        "https://logs.betterstack.com/team/#{team_id}/tail?s=#{source_id}"
      end
    end
  end
end
