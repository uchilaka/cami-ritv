# frozen_string_literal: true

require 'active_support/core_ext/integer/time'
require 'lib/commands/features_cmd'

Rails.application.configure do
  # Settings specified here will take precedence over those in config/application.rb.

  # Make code changes take effect immediately without server restart.
  config.enable_reloading = true

  # Do not eager load code on boot.
  config.eager_load = false

  # Enable server timing.
  config.server_timing = true

  # Enable/disable Action Controller caching. By default Action Controller caching is disabled.
  # Run rails dev:cache to toggle Action Controller caching.
  if Rails.root.join('tmp/caching-dev.txt').exist?
    config.action_controller.perform_caching = true
    config.action_controller.enable_fragment_cache_logging = true
    config.public_file_server.headers = { 'cache-control' => "public, max-age=#{2.days.to_i}" }
  else
    config.action_controller.perform_caching = false
  end

  # Change to :null_store to avoid any caching.
  config.cache_store = :memory_store

  # Async jobs are run in the background using SolidQueue.
  config.active_job.queue_adapter = :solid_queue
  # TODO: [LAR-332] Will explore migrating jobs to adopt SolidQueue incrementally
  #   See https://github.com/rails/solid_queue?tab=readme-ov-file#incremental-adoption
  # config.active_job.connects_to = { database: { writing: :queue } }

  # Assume all access to the app is happening through a SSL-terminating reverse proxy.
  config.assume_ssl = AppUtils.assume_ssl?

  # Store uploaded files on the local file system (see config/storage.yml for options).
  config.active_storage.service = :local

  # Don't care if the mailer can't send.
  config.action_mailer.raise_delivery_errors = false

  config.action_mailer.perform_deliveries = AppUtils.mailhog_enabled? || AppUtils.letter_opener_enabled?
  config.action_mailer.delivery_method =
    if AppUtils.letter_opener_enabled?
      :letter_opener
    else
      :smtp
    end

  # IMPORTANT: If you will be using the mailhog service for testing emails locally,
  #   be sure to set LETTER_OPENER_ENABLED=no (it is set to 'yes' by default).
  #   The LetterOpener gem will save emails as files to ./tmp/email/inbox.
  #
  # Configure the mailer to use the SMTP server
  config.action_mailer.smtp_settings =
    if AppUtils.configure_real_smtp?
      {
        address: ENV.fetch('SMTP_SERVER', Rails.application.credentials.brevo.smtp_server),
        port: ENV.fetch('SMTP_PORT', Rails.application.credentials.brevo.smtp_port),
        user_name: ENV.fetch('SMTP_USERNAME', Rails.application.credentials.brevo.smtp_user),
        password: ENV.fetch('SMTP_PASSWORD', Rails.application.credentials.brevo.smtp_password),
        enable_starttls_auto: true,
      }
    else
      { address: 'localhost', port: 1025 }
    end

  # Configure logging for the app's mail service.
  config.action_mailer.logger = Rails.logger
  # IMPORTANT: This will affect whether letter_opener can open the email in the browser or not
  # spec/environment_configuration_spec.rb pins this value here and in staging/production.
  config.action_mailer.default_url_options = VirtualOfficeManager.initial_default_url_options

  # Print deprecation notices to the Rails logger.
  config.active_support.deprecation = :log

  # Raise an error on page load if there are pending migrations.
  config.active_record.migration_error = :page_load

  # Append comments with runtime information tags to SQL queries in logs.
  config.active_record.query_log_tags_enabled = true

  # Raises error for missing translations.
  # config.i18n.raise_on_missing_translations = true

  # Annotate rendered view with file names.
  config.action_view.annotate_rendered_view_with_filenames = true

  # Raise error when a before_action's only/except options reference missing actions.
  config.action_controller.raise_on_missing_callback_actions = true

  # Basic auth for mission_control
  config.mission_control.jobs.http_basic_auth_enabled = false

  config.after_initialize do
    next if AppUtils.thor_mode?

    flipper_tables_available =
      begin
        connection = ActiveRecord::Base.connection
        connection.data_source_exists?('flipper_features') &&
          connection.data_source_exists?('flipper_gates')
      rescue ActiveRecord::NoDatabaseError,
             ActiveRecord::ConnectionNotEstablished,
             ActiveRecord::StatementInvalid
        false
      end

    # Initialize features only when Flipper's tables are available.
    FeaturesCmd.new.invoke(:init, []) if flipper_tables_available
  end
end
