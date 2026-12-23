# frozen_string_literal: true

module Arrolio
  # Structured logging facade. Replaces scattered +warn+ calls with
  # level-filtered, silencable output. Default level +:warn+ keeps
  # production rendering quiet; set +Arrolio::Logger.level = :debug+
  # or +ARROOLIO_LOG_LEVEL=debug+ to restore tracing during development.
  #
  # Ractor safety: log level and target are CONTEXT information — each
  # Ractor's Context owns its own Logger instance, and the class-level API
  # is a facade over Context.current. Nothing here touches class-level
  # mutable state.
  class Logger
    LEVELS = { debug: 0, info: 1, warn: 2, error: 3 }.freeze
    DEFAULT_LEVEL = :warn

    # The env var is read lazily, and only on the main Ractor: ENV is not
    # readable from non-main Ractors.
    def self.default_level
      return DEFAULT_LEVEL unless Context.main_ractor?

      env_level = ENV['ARROOLIO_LOG_LEVEL'].to_s.strip
      env_level.empty? ? DEFAULT_LEVEL : env_level.to_sym
    end

    attr_reader :level
    attr_accessor :target

    def initialize(level: nil, target: $stderr)
      resolved = level || self.class.default_level
      @level = LEVELS.fetch(resolved.to_sym) { LEVELS.fetch(DEFAULT_LEVEL) }
      @target = target
    end

    def level=(name)
      @level = LEVELS.fetch(name.to_sym) { LEVELS.fetch(DEFAULT_LEVEL) }
    end

    def level_name
      LEVELS.key(@level) || DEFAULT_LEVEL
    end

    def debug(msg) = emit(:debug, msg)

    def info(msg) = emit(:info, msg)

    def warn(msg) = emit(:warn, msg)

    def error(msg) = emit(:error, msg)

    # Restores default level and target.
    def reset!
      @level = LEVELS.fetch(DEFAULT_LEVEL)
      @target = $stderr
    end

    private

    def emit(level_name, msg)
      threshold = LEVELS.fetch(level_name)
      return if threshold < @level

      @target.puts "[#{level_name}] #{msg}"
    end

    # The Logger owned by the current Ractor's Context.
    class << self
      def current = Context.current.logger

      def level = current.level

      def level=(name)
        current.level = name
      end

      def level_name = current.level_name

      def target = current.target

      def target=(target)
        current.target = target
      end

      def debug(msg) = current.debug(msg)

      def info(msg) = current.info(msg)

      def warn(msg) = current.warn(msg)

      def error(msg) = current.error(msg)

      # Restores the current Ractor's Logger to defaults.
      def reset! = current.reset!
    end
  end
end
