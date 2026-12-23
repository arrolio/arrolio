# frozen_string_literal: true

require 'json'
require 'pathname'

module Arrolio
  # Native Rust-engine bindings (optional).
  #
  # The compiled extension (`ext/arrolio_native`, magnus/rb-sys) defines the
  # raw `_`-prefixed module functions over the arrolio-rs engine; this file
  # gives them a typed Ruby API: a `Flavor` value object for the flavor
  # configuration, a `Metadata` value object for document metadata, and
  # explicit keyword arguments for every engine option (no option hashes or
  # hash-key lookups).
  #
  #   flavor = Arrolio::Native::Flavor.new(
  #     name: 'sample',
  #     layout_spec: File.read('layout_spec.yml'),
  #     adapter_rules: File.read('adapter_rules.yml'),
  #     flow_rules: File.read('flow_rules.yml')
  #   )
  #   layout = Arrolio::Native.layout_json(xml, flavor)
  #   pdf = Arrolio::Native.render_pdf(xml, flavor, conformance: :pdfa4)
  #
  # A flavor directory path (String or Pathname) is accepted wherever a
  # Flavor is accepted; the engine then loads the flavor files from disk.
  # `available?` is true when the extension loaded; otherwise every entry
  # point raises `LoadError` and the pure-Ruby engine remains the reference.
  #
  # Ractor safety: the extension is loaded once, on the Ractor that loads
  # this file (the main Ractor — a non-main Ractor cannot define the
  # extension's methods), and its availability is a frozen constant, so it
  # is GLOBAL READ-ONLY state every Ractor can read. The module functions
  # are stateless (input in, JSON/bytes out) and may be called from any
  # Ractor. Flavor, Metadata and Pipeline are frozen value objects and are
  # shareable when built from shareable inputs.
  module Native
    NATIVE_STATE = begin
      ruby_version = RUBY_VERSION.split('.').take(2).join('.')
      begin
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

    # In-memory flavor configuration (layout_spec / adapter_rules / flow_rules).
    class Flavor
      attr_reader :name, :layout_spec, :adapter_rules, :flow_rules

      def initialize(layout_spec:, adapter_rules:, flow_rules:, name: nil)
        @name = name.to_s.dup.freeze
        @layout_spec = layout_spec.to_s.dup.freeze
        @adapter_rules = adapter_rules.to_s.dup.freeze
        @flow_rules = flow_rules.to_s.dup.freeze
        freeze
      end

      # Loads a flavor directory (`layout_spec.yml`, `adapter_rules.yml`,
      # `flow_rules.yml`) into an in-memory Flavor.
      def self.load(directory, name: nil)
        dir = File.expand_path(directory.to_s)
        new(
          name: name || File.basename(dir),
          layout_spec: File.read(File.join(dir, 'layout_spec.yml')),
          adapter_rules: File.read(File.join(dir, 'adapter_rules.yml')),
          flow_rules: File.read(File.join(dir, 'flow_rules.yml'))
        )
      end

      def ==(other)
        other.is_a?(Flavor) &&
          name == other.name &&
          layout_spec == other.layout_spec &&
          adapter_rules == other.adapter_rules &&
          flow_rules == other.flow_rules
      end
      alias eql? ==

      def hash
        [self.class, name, layout_spec, adapter_rules, flow_rules].hash
      end
    end

    # Document metadata (title/author/lang/direction plus arbitrary extras).
    class Metadata
      attr_reader :title, :author, :lang, :direction, :extras

      def initialize(title: nil, author: nil, lang: nil, direction: nil, **extras)
        @title = frozen_string(title)
        @author = frozen_string(author)
        @lang = frozen_string(lang)
        @direction = frozen_string(direction)
        # Deep-freezes the extras (including nested values) so the Metadata
        # value object is Ractor-shareable like the rest of its fields.
        @extras = Ractor.make_shareable(extras)
        freeze
      end

      # All metadata entries as a plain Hash (used to build the FFI payload).
      def entries
        entries = {}
        entries['title'] = title.to_s unless title.nil?
        entries['author'] = author.to_s unless author.nil?
        entries['lang'] = lang.to_s unless lang.nil?
        entries['direction'] = direction.to_s unless direction.nil?
        extras.each { |key, value| entries[key.to_s] = value }
        entries
      end

      private

      def frozen_string(value)
        value.nil? ? nil : value.to_s.dup.freeze
      end
    end

    # Binds a flavor and engine options for reuse across documents.
    # Options are deep-frozen: the pipeline is an immutable value object
    # that can be shared across Ractors (inputs must be shareable too).
    #
    #   pipeline = Arrolio::Native::Pipeline.new(flavor, metadata: metadata)
    #   pipeline.layout_json(xml)
    #   pipeline.render_pdf(xml)
    class Pipeline
      attr_reader :flavor, :options

      def initialize(flavor, **options)
        @flavor = flavor
        # Deep-freezes the options (including nested values) so the Pipeline
        # value object is Ractor-shareable like the Flavor it carries.
        @options = Ractor.make_shareable(options)
        freeze
      end

      # Runs the flavor pipeline and returns the canonical PSM `layout.json`.
      def layout_json(xml)
        Native.layout_json(xml, flavor, **options)
      end

      # Runs the flavor pipeline and returns the canonical PPS artifact.
      def pps_json(xml)
        Native.pps_json(xml, flavor, **options)
      end

      # Runs the flavor pipeline and returns the canonical `diagnostics.json`.
      def diagnostics_json(xml)
        Native.diagnostics_json(xml, flavor, **options)
      end

      # Converts flavor XML to the Content model and returns `content.json`.
      def content_json(xml)
        Native.content_json(xml, flavor, **options)
      end

      # Renders flavor XML to multi-page PDF bytes (binary String).
      def render_pdf(xml)
        Native.render_pdf(xml, flavor, **options)
      end

      # Renders the PPS pages as SVG preview documents (Array of Strings).
      def render_svg_pages(xml)
        Native.render_svg_pages(xml, flavor, **options)
      end

      # Renders the flavor pipeline as a fixed-layout HTML5 document.
      def render_html(xml)
        Native.render_html(xml, flavor, **options)
      end

      # Packages the flavor pipeline as a fixed-layout EPUB 3 (binary String).
      def render_epub(xml)
        Native.render_epub(xml, flavor, **options)
      end
    end

    class << self
      # Whether the compiled native extension loaded successfully.
      def available?
        NATIVE_STATE == :loaded
      end

      # Engine crate version (e.g. "0.1.0").
      def version
        ensure_loaded!
        _version
      end

      # Runs the flavor pipeline and returns the canonical PSM `layout.json`.
      def layout_json(xml, flavor, **options)
        ensure_loaded!
        flavor_dir, options_json = prepare(flavor, **options)
        _layout_json(xml.to_s, flavor_dir, options_json)
      end

      # Runs the flavor pipeline and returns the canonical PPS artifact.
      def pps_json(xml, flavor, **options)
        ensure_loaded!
        flavor_dir, options_json = prepare(flavor, **options)
        _pps_json(xml.to_s, flavor_dir, options_json)
      end

      # Runs the flavor pipeline and returns the canonical `diagnostics.json`.
      def diagnostics_json(xml, flavor, **options)
        ensure_loaded!
        flavor_dir, options_json = prepare(flavor, **options)
        _diagnostics_json(xml.to_s, flavor_dir, options_json)
      end

      # Converts flavor XML to the Content model and returns `content.json`.
      def content_json(xml, flavor, **options)
        ensure_loaded!
        flavor_dir, options_json = prepare(flavor, **options)
        _content_json(xml.to_s, flavor_dir, options_json)
      end

      # Renders flavor XML to multi-page PDF bytes (binary String).
      # `conformance:` selects a PDF conformance claim (`:pdfa4`, `:pdfa4f`,
      # `:pdfa4e`, `:pdfua2`, `:wtpdf1r`, `:wtpdf1a`).
      def render_pdf(xml, flavor, **options)
        ensure_loaded!
        flavor_dir, options_json = prepare(flavor, **options)
        _render_pdf(xml.to_s, flavor_dir, options_json)
      end

      # Renders the PPS pages as SVG preview documents (Array of Strings).
      def render_svg_pages(xml, flavor, **options)
        ensure_loaded!
        flavor_dir, options_json = prepare(flavor, **options)
        _render_svg_pages(xml.to_s, flavor_dir, options_json)
      end

      # Renders the flavor pipeline as a fixed-layout HTML5 document.
      def render_html(xml, flavor, **options)
        ensure_loaded!
        flavor_dir, options_json = prepare(flavor, **options)
        _render_html(xml.to_s, flavor_dir, options_json)
      end

      # Packages the flavor pipeline as a fixed-layout EPUB 3 (binary String).
      def render_epub(xml, flavor, **options)
        ensure_loaded!
        flavor_dir, options_json = prepare(flavor, **options)
        _render_epub(xml.to_s, flavor_dir, options_json)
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

      # Kept for callers that used the lazy loader: the extension is loaded
      # once when this file loads, so the state is the NATIVE_STATE constant
      # rather than mutable module state.
      def native_load!
        NATIVE_STATE
      end

      private

      def ensure_loaded!
        return if NATIVE_STATE == :loaded

        raise LoadError,
              'arrolio native extension is not available; the pure-Ruby ' \
              'backend remains in use'
      end

      def prepare(flavor, input_path: nil, extra_image_dirs: nil, logo_path: nil,
                  strict: false, max_passes: nil, metadata: nil, conformance: nil)
        flavor_dir = resolve_flavor(flavor)
        options = {}
        options['flavor'] = flavor_payload(flavor) if flavor.is_a?(Flavor)
        options['input_path'] = input_path.to_s unless input_path.nil?
        unless extra_image_dirs.nil?
          options['extra_image_dirs'] = Array(extra_image_dirs).map(&:to_s)
        end
        options['logo_path'] = logo_path.to_s unless logo_path.nil?
        options['strict'] = true if strict
        options['max_passes'] = Integer(max_passes) unless max_passes.nil?
        options['metadata'] = metadata_payload(metadata) unless metadata.nil?
        options['conformance'] = conformance.to_s unless conformance.nil?
        [flavor_dir, options.empty? ? nil : JSON.generate(options)]
      end

      def resolve_flavor(flavor)
        case flavor
        when Flavor then ''
        when String then flavor
        when Pathname then flavor.to_s
        else
          raise ArgumentError,
                'flavor must be an Arrolio::Native::Flavor, a flavor directory ' \
                'String or a Pathname'
        end
      end

      def flavor_payload(flavor)
        {
          'name' => flavor.name,
          'layout_spec' => flavor.layout_spec,
          'adapter_rules' => flavor.adapter_rules,
          'flow_rules' => flavor.flow_rules
        }
      end

      def metadata_payload(metadata)
        case metadata
        when Metadata then metadata.entries
        when Hash then metadata
        else
          raise ArgumentError,
                'metadata must be an Arrolio::Native::Metadata or a Hash'
        end
      end
    end
  end
end
