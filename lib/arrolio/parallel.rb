# frozen_string_literal: true

require 'etc'

module Arrolio
  # Fan-out over Ractors — the parallel front door of the gem.
  #
  # Every job runs on its own Ractor, so it owns a fresh Arrolio::Context
  # (metrics caches, logger, artifact cache) while read-only content is
  # shared: Global entries, frozen constants (the glyph-name table, the
  # diagnostic registry) and the sealed PARG artifact once the main Ractor
  # has parsed it. Concurrency is bounded by +workers:+ (default: one per
  # processor), results come back in input order whatever the completion
  # order, and a failing job fails the whole call with WorkerError carrying
  # the worker's exception as +cause+.
  #
  #   pdfs = Arrolio::Parallel.render_pdfs(xmls, flavor, workers: 4)
  #   layouts = Arrolio::Parallel.map(xmls) do |xml|
  #     Arrolio::Native.layout_json(xml, MY_FLAVOR) # constants/method calls only
  #   end
  #
  # A job block may only call worker-safe API — on the current dependency
  # floors that is the whole gem: Arrolio::Native, the pure-Ruby pipeline
  # (ConfigDrivenPipeline: REXML adapter, Eikogram::Pdf renderer, Fontisan
  # metrics and embedding, Mml MathML), AFM metrics, LayoutSpec/Style
  # loading and PSM/PPS/ModelLanguage parse+print. Two contracts remain:
  # registration APIs (Global.register/reset!, Flavor::Registry.register/
  # reset!) are main-Ractor only, and Fontist lookups need the application's
  # boot phase (Fontist.publish_ractor_state! in the main Ractor) — a worker
  # without it gets RactorContractError. The block must respect Ruby's
  # isolation rule for the outer values it captures: Ruby 3.4 rejects any
  # outer local variable (ArgumentError), Ruby 4.1+ shares shareable captures
  # and rejects unshareable ones (Ractor::IsolationError).
  #
  # Without usable Ractors (JRuby, TruffleRuby, Windows, Ruby 3.3) or with
  # +workers: 1+ the jobs run sequentially with identical results and error
  # semantics.
  #
  # Implementation note: one Ractor per job (not a long-lived worker pool) —
  # `Ractor.select` over one-shot Ractors is the only messaging pattern that
  # behaves the same on Ruby 3.4 through 4.1 (Ractor::Port is 4.0+ and
  # loop-shaped workers intermittently deadlock on 3.3). Ruby 3.3 is excluded
  # altogether: `Ractor.select` deadlocks there once a worker has died with
  # an exception (verified on 3.3.14), which would hang every failing call.
  module Parallel
    # A job raised inside its Ractor; +index+ is the job's position in the
    # input and +cause+ the worker's exception.
    class WorkerError < Arrolio::Error
      attr_reader :index

      def initialize(index, cause)
        super("parallel job #{index.inspect} failed: #{cause.class}: " \
              "#{cause.message.lines.first.to_s.strip}")
        @index = index
        set_backtrace(cause.backtrace) if cause.backtrace
      end
    end

    NATIVE_RENDER_METHODS = %i[
      layout_json pps_json diagnostics_json content_json
      render_pdf render_svg_pages render_html render_epub
    ].freeze

    WINDOWS_PLATFORM = /mswin|mingw|windows/.match?(RUBY_PLATFORM)
    DEADLOCKING_RUBY = RUBY_VERSION.start_with?('3.3.')

    class << self
      # True where jobs may run on Ractors: CRuby with Ractor, except Windows
      # and Ruby 3.3 (see the implementation note above).
      def parallel_available?
        RUBY_ENGINE == 'ruby' && defined?(Ractor) && !WINDOWS_PLATFORM && !DEADLOCKING_RUBY
      end

      # The default worker count: one job per processor.
      def default_workers
        Etc.nprocessors
      end

      # Runs +job+ over +items+ on up to +workers+ Ractors and returns the
      # results in input order. +job+ receives one item and must be
      # self-contained (arguments, constants and method calls only).
      def map(items, workers: default_workers, &job)
        raise ArgumentError, 'Parallel.map needs a job block' unless job

        items = items.to_a
        return items.map(&job) unless run_in_parallel?(items, workers)

        fan_out(items, workers) { |item| Ractor.new(item, &job) }
      end

      # Runs one Arrolio::Native engine method over every XML document:
      #
      #   +method:+  layout_json, pps_json, diagnostics_json, content_json,
      #              render_pdf (default), render_svg_pages, render_html
      #              or render_epub
      #   +options+  the engine options that method accepts (strict:,
      #              metadata:, conformance:, ...)
      def render(xmls, flavor, method: :render_pdf, workers: default_workers, **options)
        method = method.to_sym
        unless NATIVE_RENDER_METHODS.include?(method)
          raise ArgumentError,
                "unknown native render method #{method.inspect}; expected one of " \
                "#{NATIVE_RENDER_METHODS.inspect}"
        end

        xmls = xmls.to_a
        unless run_in_parallel?(xmls, workers)
          return xmls.map { |xml| Arrolio::Native.public_send(method, xml, flavor, **options) }
        end

        results = fan_out(xmls, workers) do |xml|
          Ractor.new(xml, flavor, method, options) do |document, fl, m, opts|
            [:ok, Arrolio::Native.public_send(m, document, fl, **opts)]
          rescue ScriptError, StandardError => e
            # Exceptions cannot cross a Ractor boundary: ship the description
            # and rebuild the error on the main Ractor (this also keeps Ruby
            # from reporting the worker's exception on stderr).
            [:error, e.class.name, e.message.to_s, e.backtrace]
          end
        end
        results.each_with_index do |(status, value, message, backtrace), index|
          next if status == :ok

          failure = rebuild_error(value, message, backtrace)
          raise WorkerError.new(index, failure), cause: failure
        end
        results.map { |(_status, value)| value }
      end

      # Every XML document rendered to PDF bytes.
      def render_pdfs(xmls, flavor, workers: default_workers, **options)
        render(xmls, flavor, method: :render_pdf, workers: workers, **options)
      end

      # Every XML document laid out to the canonical PSM `layout.json`.
      def layout_jsons(xmls, flavor, workers: default_workers, **options)
        render(xmls, flavor, method: :layout_json, workers: workers, **options)
      end

      private

      # Rebuilds the worker's exception from its class name, message and
      # backtrace; falls back to Arrolio::Error when the class is unknown.
      def rebuild_error(class_name, message, backtrace)
        klass = class_name.split('::').reject(&:empty?).reduce(Object) do |mod, name|
          mod.const_get(name, false)
        end
        klass.exception(message).tap { |error| error.set_backtrace(backtrace) }
      rescue NameError, ArgumentError
        Arrolio::Error.new("#{class_name}: #{message}").tap { |error| error.set_backtrace(backtrace) }
      end

      def run_in_parallel?(items, workers)
        parallel_available? && workers.to_i > 1 && items.size > 1
      end

      # Runs +builder+ (which must return a fresh Ractor) for up to +workers+
      # items at a time and collects the results in input order.
      def fan_out(items, workers)
        results = Array.new(items.size)
        queue = items.each_with_index.to_a
        active = {}.compare_by_identity

        until active.empty? && queue.empty?
          while active.size < workers && queue.any?
            item, index = queue.shift
            active[yield(item)] = index
          end

          ractor, value = Ractor.select(*active.keys)
          results[active.delete(ractor)] = value
        end
        results
      rescue Ractor::RemoteError => e
        raise WorkerError.new(active[e.ractor], e.cause), cause: e.cause
      end
    end
  end
end
