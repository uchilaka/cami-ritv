# frozen_string_literal: true

# See https://stackoverflow.com/a/837593/3726759
app_path = File.join(Dir.pwd, 'app')
$LOAD_PATH.unshift(app_path) unless $LOAD_PATH.include?(app_path)

require 'thor'
require 'awesome_print'
require 'flipper'
require 'flipper/adapters/active_record'
require 'concerns/operating_system_detectable'
require 'lar_city/cli/utils'

# Conventions for command or task implementation classes:
# - Use the namespace method to define a namespace for the Thor class.
# - Use the desc method to define a description for the command.
# - Use the method_option method to define options for the command.
# - Use the say method to output text to the console.
# - All text verbose output should be in Thor::Shell::Color::MAGENTA.
module LarCity
  # Base class for the Thor commands under lib/commands and lib/tasks. It sits at
  # LarCity (not LarCity::CLI) because the fixture and top-level commands subclass
  # it too; the helper mixins it pulls in still live in LarCity::CLI.
  class BaseCmd < Thor
    def self.exit_on_failure?
      true
    end

    no_commands do
      include OperatingSystemDetectable
      include CLI::EnvHelpers
      include CLI::OutputHelpers
    end

    define_env_options(self, class_options: true)
    define_output_options(self, class_options: true)

    no_commands do
      include CLI::Interruptible
      include CLI::Reversible
      include CLI::Runnable

      def config_file_exists?(name:)
        current_config_file = config_file(name:)
        if Dir.exist?(current_config_file)
          raise StandardError, <<~ERROR_MSG
            #{current_config_file} is a directory - it should be a file. \
            This can result if you attempted to start your app (dockerized) services \
            before the app has had the chance to process the templates \
            and setup your configuration files. The root cause is docker compose \
            attempting to mount a file that doesn't exist (which creates a folder \
            by default). Delete the directory and re-try the command.
          ERROR_MSG
        end

        File.exist?(current_config_file)
      end

      protected

      def config_file_from(template:)
        File.basename(template, File.extname(template))
      end

      def config_file(name:)
        Rails.root.join('config', name).to_s
      end
    end
  end
end
