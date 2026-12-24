# frozen_string_literal: true

module Arrolio
  module Flavor
    # Flavor registry. Flavors register their pipeline class at
    # load time; applications look up flavors by name. This enables
    # multiple flavors to coexist without
    # the core engine knowing about any of them.
    #
    # Ractor safety: the registry is GLOBAL READ-ONLY content. Every
    # registration rebinds +@flavors+ to a new frozen Hash, so what Ractors
    # read is frozen and shareable; registration stays a load-time,
    # main-Ractor operation (Ruby rejects class-instance-variable writes
    # from non-main Ractors).
    #
    # A flavor's pipeline class must respond to:
    #   .render(xml, io:, **opts) — render XML to PDF bytes
    #
    # Example:
    #   Arrolio::Flavor::Registry.register(:my_flavor, Arrolio::MyFlavorPipeline)
    #   Arrolio::Flavor::Registry.for(:my_flavor).render(xml, io: io)
    class Registry
      @flavors = {}.freeze

      class << self
        attr_reader :flavors

        # Register a flavor by name. +pipeline_class+ must respond
        # to +.render(xml, io:, **opts)+.
        def register(name, pipeline_class)
          Context.require_main_ractor!(
            'Arrolio::Flavor::Registry.register',
            reason: 'flavors register their pipeline at load time, on the main Ractor'
          )
          @flavors = @flavors.merge(name.to_sym => pipeline_class).freeze
          pipeline_class
        end

        # Look up a registered flavor. Returns the pipeline class
        # or raises if not found.
        def for(name)
          key = name.to_sym
          @flavors[key] ||
            raise(ArgumentError,
                  "Unknown flavor #{name.inspect}; registered: #{@flavors.keys.inspect}")
        end

        # All registered flavor names.
        def names
          @flavors.keys
        end

        # Is a flavor registered?
        def registered?(name)
          @flavors.key?(name.to_sym)
        end

        # Clear all registrations — used in specs.
        def reset!
          Context.require_main_ractor!(
            'Arrolio::Flavor::Registry.reset!',
            reason: 'flavor registrations are managed on the main Ractor'
          )
          @flavors = {}.freeze
        end
      end
    end
  end
end
