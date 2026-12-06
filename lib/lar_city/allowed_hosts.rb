# frozen_string_literal: true

require 'active_support/configuration_file'
require 'active_support/core_ext/hash/keys'

module LarCity
  # Resolves the hosts an environment allows from config/allowed_hosts.yml: the `shared`
  # hosts followed by the environment's own, de-duplicated.
  #
  # Why not `config_for(:allowed_hosts)`: Rails only merges a `shared:` section into a
  # hash-shaped environment, and it does so with `deep_merge`, which REPLACES arrays
  # instead of concatenating them. An environment's `hosts:` would silently discard the
  # shared ones. So the file is parsed the same way `config_for` parses it (ERB, then
  # YAML), and the lists are joined here.
  #
  # This runs from config/application.rb, before the app is configured, so it needs
  # nothing beyond ActiveSupport (and no Rails.root).
  module AllowedHosts
    DEFAULT_PATH = File.expand_path('../../config/allowed_hosts.yml', __dir__)

    class << self
      # @param env [String, Symbol] the environment section to read, e.g. Rails.env
      # @param path [String, Pathname] the YAML file
      # @return [Array<String>] shared hosts first, then the environment's, without repeats
      # @raise [KeyError] when the file has no section for env (or env is `shared`).
      #   Failing to boot beats quietly allowing only the shared hosts.
      # @raise [ArgumentError] when a section's `hosts` is not a list, a host is blank, or
      #   env resolves no hosts at all. An empty config.hosts switches HostAuthorization
      #   off, and a blank host allows an empty Host header (and, in cors.rb, any origin).
      def for(env, path: DEFAULT_PATH)
        config = ActiveSupport::ConfigurationFile.parse(path.to_s).deep_stringify_keys
        env = env.to_s
        raise KeyError, "#{path} has no section for the #{env} environment" if env == 'shared' || !config.key?(env)

        hosts = (hosts_in(config, 'shared') + hosts_in(config, env)).uniq
        raise ArgumentError, "#{path} lists no hosts for #{env}" if hosts.empty?

        hosts
      end

      private

      def hosts_in(config, section)
        return [] unless config.key?(section)

        entry = config[section]
        unless entry.is_a?(Hash) && entry['hosts'].is_a?(Array)
          raise ArgumentError,
                "#{section} in allowed_hosts.yml must be a map with a `hosts:` list, got #{entry.inspect}"
        end

        entry['hosts'].map do |host|
          host = host.to_s.strip
          raise ArgumentError, "blank host in #{section} in allowed_hosts.yml" if host.empty?

          host
        end
      end
    end
  end
end
