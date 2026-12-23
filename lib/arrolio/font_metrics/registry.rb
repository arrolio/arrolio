# frozen_string_literal: true

module Arrolio
  module FontMetrics
    # Per-Context font metrics registry. Ractor safety: the metrics cache and
    # the TTF path table are CONTEXT information owned by one Ractor's
    # Context; the class-level API is a facade over Context.current.metrics.
    class Registry
      attr_reader :ttf_paths

      def initialize
        @cache = {}
        @ttf_paths = {}
      end

      def register_ttf(font_name, path)
        @ttf_paths[font_name.to_s] = path
        @cache.delete(font_name.to_s)
        path
      end

      def register_ttf_all(paths, strict: false)
        missing = []
        paths.each do |name, path|
          register_ttf(name, path)
          missing << [name, path] if strict && path && File.exist?(path) == false
        end
        return unless strict && missing.any?

        raise Arrolio::RenderError.new(
          'strict mode: missing required font files: ' +
            missing.map { |name, path| "#{name}=#{path}" }.join(', '),
          missing_fonts: missing
        )
      end

      def [](font_name)
        key = font_name.to_s
        return @cache[key] if @cache.key?(key)

        if @ttf_paths.key?(key) && File.exist?(@ttf_paths[key])
          @cache[key] = TrueTypeMetrics.from_file(key, @ttf_paths[key])
          return @cache[key]
        end

        @cache[key] = AfmMetrics.for_name(key)
      end

      def known?(font_name)
        !self[font_name].nil?
      end

      def reset!
        @cache.clear
        @ttf_paths.clear
      end

      # Facade over the current Ractor's Context registry.
      class << self
        def [](font_name)
          Context.current.metrics[font_name]
        end

        def register_ttf(font_name, path)
          Context.current.metrics.register_ttf(font_name, path)
        end

        def register_ttf_all(paths, strict: false)
          Context.current.metrics.register_ttf_all(paths, strict: strict)
        end

        def ttf_paths
          Context.current.metrics.ttf_paths
        end

        def known?(font_name)
          Context.current.metrics.known?(font_name)
        end

        def reset!
          Context.current.metrics.reset!
        end
      end
    end
  end
end
