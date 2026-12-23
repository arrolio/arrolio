# frozen_string_literal: true

module Arrolio
  # Per-Ractor execution context — the single owner of mutable state.
  #
  # Ractor safety model (the Context architecture):
  #
  #   * GLOBAL READ-ONLY content can be shared: frozen constants, immutable
  #     value objects, and frozen+shareable registries (Flavor::Registry,
  #     Ractor.make_shareable'd data). Sharing is safe by construction —
  #     never because something merely looks immutable.
  #   * CONTEXT information is NOT shared: logger settings, font metrics
  #     caches, parsed diagnostics, and every other piece of mutable working
  #     state live on a Context owned by exactly one Ractor.
  #   * A Context is never passed across a Ractor boundary. Each Ractor uses
  #     its own (Context.current) or an explicitly constructed one.
  #
  # The gem's autoload tree and the native extension must be loaded on the
  # MAIN Ractor before Ractors are spawned — Ruby forbids defining constants
  # owned by another Ractor. Context.warm! performs that load.
  class Context
    STORAGE_KEY = :arrolio_context

    class << self
      # The Context owned by the current Ractor (created on first use).
      def current
        Ractor.current[STORAGE_KEY] ||= new
      end

      # Runs the block with +context+ as the current Ractor's Context,
      # restoring the previous Context afterwards.
      def use(context)
        previous = Ractor.current[STORAGE_KEY]
        Ractor.current[STORAGE_KEY] = context
        yield context
      ensure
        Ractor.current[STORAGE_KEY] = previous
      end

      # Runs the block with a fresh Context (spec isolation).
      def isolated(&block)
        use(new, &block)
      end

      # Resolves the gem's autoload tree and the native extension on the
      # current Ractor. Call once on the MAIN Ractor before spawning Ractors.
      def warm!
        warm_module(Arrolio)
        self
      end

      private

      def warm_module(mod, seen = {}.compare_by_identity)
        return if seen.key?(mod)

        seen[mod] = true
        mod.constants(false).each do |name|
          value = mod.const_get(name)
          warm_module(value, seen) if value.is_a?(Module) && value != mod
        end
      end
    end

    attr_reader :logger, :metrics, :diagnostics

    def initialize(logger: nil, metrics: nil, diagnostics: nil)
      @logger = logger || Arrolio::Logger.new
      @metrics = metrics || Arrolio::FontMetrics::Registry.new
      @diagnostics = diagnostics || Arrolio::Diagnostics::Registry.new
    end
  end
end
