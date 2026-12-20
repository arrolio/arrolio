# frozen_string_literal: true

require 'json'

module Arrolio
  # Native Rust-engine bindings (optional).
  #
  # The compiled extension (`ext/arrolio_native`, magnus/rb-sys) defines the
  # raw `_`-prefixed module functions over the arrolio-rs engine; this file
  # wraps them with option hashes and a lazy loader. `available?` is true
  # when the extension loaded; otherwise every entry point raises `LoadError`
  # and the pure-Ruby engine remains the reference implementation.
  #
  # Options passed as a Hash (or JSON string) are serialized to the
  # JSON options vocabulary shared by every arrolio binding: `input_path`,
  # `extra_image_dirs`, `logo_path`, `strict`, `max_passes`, `metadata`,
  # `conformance`, `flavor` (in-memory flavor sources).
  module Native
    class << self
      # Whether the compiled native extension loaded successfully.
      def available?
        native_load! == :loaded
      end

      # Engine crate version (e.g. "0.1.0").
      def version
        ensure_loaded!
        _version
      end

      # Runs the flavor pipeline and returns the canonical PSM `layout.json`.
      def layout_json(xml, flavor_dir = '', options = nil)
        ensure_loaded!
        _layout_json(xml.to_s, flavor_dir.to_s, options_json(options))
      end

      # Runs the flavor pipeline and returns the canonical PPS artifact.
      def pps_json(xml, flavor_dir = '', options = nil)
        ensure_loaded!
        _pps_json(xml.to_s, flavor_dir.to_s, options_json(options))
      end

      # Runs the flavor pipeline and returns the canonical `diagnostics.json`.
      def diagnostics_json(xml, flavor_dir = '', options = nil)
        ensure_loaded!
        _diagnostics_json(xml.to_s, flavor_dir.to_s, options_json(options))
      end

      # Converts flavor XML to the Content model and returns `content.json`.
      def content_json(xml, flavor_dir = '', options = nil)
        ensure_loaded!
        _content_json(xml.to_s, flavor_dir.to_s, options_json(options))
      end

      # Renders flavor XML to multi-page PDF bytes (binary String).
      def render_pdf(xml, flavor_dir = '', options = nil)
        ensure_loaded!
        _render_pdf(xml.to_s, flavor_dir.to_s, options_json(options))
      end

      # Renders the PPS pages as SVG preview documents (Array of Strings).
      def render_svg_pages(xml, flavor_dir = '', options = nil)
        ensure_loaded!
        _render_svg_pages(xml.to_s, flavor_dir.to_s, options_json(options))
      end

      # Renders the flavor pipeline as a fixed-layout HTML5 document.
      def render_html(xml, flavor_dir = '', options = nil)
        ensure_loaded!
        _render_html(xml.to_s, flavor_dir.to_s, options_json(options))
      end

      # Packages the flavor pipeline as a fixed-layout EPUB 3 (binary String).
      def render_epub(xml, flavor_dir = '', options = nil)
        ensure_loaded!
        _render_epub(xml.to_s, flavor_dir.to_s, options_json(options))
      end

      # Validates a JSON model document; returns the summary JSON string.
      def validate_json(text)
        ensure_loaded!
        _validate_json(text.to_s)
      end

      # Returns the model-language dialect keyword (psm/pps/layoutspec).
      def detect_dialect(input)
        ensure_loaded!
        _detect_dialect(input.to_s)
      end

      # Returns the canonical projection of a model-language document.
      def format_model_language(input)
        ensure_loaded!
        _format_model_language(input.to_s)
      end

      # Loads the extension once (lazily). Returns :loaded or :unavailable.
      def native_load!
        return @native_state unless @native_state.nil? || @native_state == :pending

        @native_state = :pending
        @native_state = begin
          ruby_version = RUBY_VERSION.split('.').take(2).join('.')
          require "arrolio/#{ruby_version}/arrolio_native"
          :loaded
        rescue LoadError
          begin
            require 'arrolio/arrolio_native'
            :loaded
          rescue LoadError
            :unavailable
          end
        end
      end

      private

      def ensure_loaded!
        return if native_load! == :loaded

        raise LoadError,
              'arrolio native extension is not available; the pure-Ruby ' \
              'backend remains in use'
      end

      def options_json(options)
        return nil if options.nil?
        return options if options.is_a?(String)

        JSON.generate(options)
      end
    end
  end
end
