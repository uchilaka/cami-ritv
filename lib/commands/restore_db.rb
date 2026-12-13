# frozen_string_literal: true

require 'shellwords'
require 'lar_city/base_cmd_stack'
require 'lar_city/cli/utils'

class RestoreDb < Thor::Group
  include LarCity::BaseCmdStack

  attr_reader :data_source_file, :restore_file

  namespace 'restore-db'

  class_option :target,
               type: :string,
               required: true,
               desc: 'Target database to restore (e.g., crm)',
               enum: %w[primary crm],
               default: 'primary'

  class_option :latest_backup,
               type: :boolean,
               desc: 'Automatically select the latest backup file without prompting',
               default: false

  desc 'Command to restore a database from a backup file'

  def check_for_available_backups
    list_available_backups
  end

  def select_backup_file_from_prioritized_list
    @data_source_file = selected_data_source_file
    while data_source_file.nil?
      say_warning 'Invalid selection. Please try again.'
      @data_source_file = selected_data_source_file
    end
    say_info "Selected backup file: #{data_source_file}"
  end

  def copy_backup_file_to_mounted_volume
    source_path = File.join(backup_path, data_source_file)
    say_highlight "Source backup file path: #{source_path}" if verbose?
    @restore_file = "#{options[:target]}_restore.dump"
    dest_path = File.join(downloads_path, restore_file)
    say_highlight "Destination mounted path: #{dest_path}" if verbose?
    say_info "Copying backup file from '#{source_path}' to '#{dest_path}'"
    FileUtils.cp(source_path, dest_path, verbose: verbose?, noop: pretend?)
  end

  def restore_database_from_backup
    database_config = Rails.application.config_for(:database)[:primary]
    username, port, host, password =
      database_config.values_at(:username, :port, :host, :password)
    cmd_parts = %w[pg_restore --jobs 8 --clean]
    cmd_parts << "--verbose" if verbose?
    # Runnable#run joins these into one string and runs it through a shell, so every
    # value from config is escaped: hand-written quotes break on a value that contains
    # a quote, and let it inject commands.
    cmd_parts += {
      username:, host:, port:, dbname: restore_database,
    }.map { |flag, value| "--#{flag}=#{Shellwords.escape(value.to_s)}" }
    cmd_parts << (password.blank? ? '--no-password' : '--password')
    cmd_parts << Shellwords.escape(restore_source_path)
    run *cmd_parts
  end

  no_commands do
    def use_latest_backup?
      options[:latest_backup] == true
    end

    def restore_database
      case options[:target]
      when 'crm'
        "twenty_crm_#{Rails.env}"
      else
        "sails_#{Rails.env}"
      end
    end

    def restore_source_path(context: nil)
      base_path = context.to_s == 'container' ? '/usr/local/downloads' : downloads_path
      File.join(base_path, restore_file)
    end

    def selected_data_source_file
      file_pos = use_latest_backup? ? "1" : prompt_for_data_source_file
      if prioritized_recent_backup_files.empty?
        resource = 'Database backup files'
        raise StandardError, I18n.t('exceptions.not_found_short', resource:)
      end

      prioritized_recent_backup_files[file_pos.to_i - 1]
    end

    def prompt_for_data_source_file(cli: HighLine.new)
      additional_info = " for target '#{options[:target]}'"
      data_source_prompt =
        I18n.t('prompts.select_db_backup_source_file', additional_info:)
      cli.ask data_source_prompt do |q|
        q.validate = %r{\A[1-3]\Z}
      end
    end

    def list_available_backups
      files = prioritized_recent_backup_files
      if files.empty?
        say_warning 'No backup files found.'
      else
        say_info "Last 3 available backup files for target (latest first) '#{options[:target]}':"
        prioritized_recent_backup_files.each_with_index do |file, pos|
          natural_pos = pos + 1
          say " (#{natural_pos}) #{file}"
        end
      end
    end

    def prioritized_recent_backup_files
      sorted_files =
        available_backup_files.sort_by do |filename|
          file_timestamp = extract_timestamp(filename)
          timestamp =
            if file_timestamp.present?
              file_timestamp
            else
              backup_file = File.join(backup_path, filename)
              File.mtime(backup_file)
            end
          timestamp.to_i
        end
      recent_files = sorted_files.last(3)
      recent_files.reverse
    end

    def available_backup_files
      Dir.glob(File.join(backup_path, "#{options[:target]}*.dump")).map { |f| File.basename(f) }
    end

    def app_store_volume_path
      Rails.root.join('db', Rails.env, 'postgres')
    end

    def backup_path
      File.join(app_store_volume_path, 'backups')
    end

    def downloads_path
      File.join(app_store_volume_path, 'downloads')
    end
  end
end
