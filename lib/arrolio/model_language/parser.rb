# frozen_string_literal: true

require 'parsanol'

module Arrolio
  module ModelLanguage
    # Parses the shared model language through the sealed PARG artifact
    # compiled from +arrolio-model.parg+ (the same grammar and artifact the
    # Rust crate embeds). The grammar is the syntax authority; this class
    # decodes the frozen parse tree into the ModelLanguage AST.
    class Parser
      ARTIFACT_PATH = File.expand_path('../../../data/arrolio/arrolio-model.json', __dir__).freeze
      ARTIFACT_KEY = :model_language_artifact
      VALUE_CAPTURES = %i[str num bool null word list map call form].freeze

      class << self
        # The parsed PARG artifact for +context+ (default: the current
        # Ractor's Context). The artifact is immutable once parsed, so the
        # main Ractor publishes it as GLOBAL READ-ONLY content (a frozen
        # snapshot every Ractor reads); a worker that parses before the main
        # Ractor ever did builds a private copy on its own Context instead.
        def artifact(context: Context.current)
          context.artifacts.fetch(ARTIFACT_KEY) do
            if Context.main_ractor?
              Global.load(ARTIFACT_KEY) { Ractor.make_shareable(load_artifact) }
            elsif Global.key?(ARTIFACT_KEY)
              Global[ARTIFACT_KEY]
            else
              load_artifact
            end
          end
        end

        private

        def load_artifact
          Parsanol::PARG::Artifact.from_json(File.read(ARTIFACT_PATH))
        end
      end

      def initialize(source, context: Context.current)
        @source = source
        @context = context
      end

      def parse
        shape = self.class.artifact(context: @context).parse('main', @source)
        decode_document(shape)
      rescue Parsanol::ParseFailed => e
        raise parse_failure(e)
      end

      private

      def parse_failure(error)
        diagnostic = error.diagnostic
        return LanguageError.new(error.message) unless diagnostic

        message = diagnostic.message.sub(
          /\AParse failed at offset \d+ \(line \d+, column \d+\): /, ''
        )
        LanguageError.new(message, line: diagnostic.line, column: diagnostic.column)
      end

      def malformed(what)
        raise LanguageError, "malformed parse tree: #{what}"
      end

      def slice?(node)
        node.is_a?(Parsanol::Slice)
      end

      def captures(node, name)
        case node
        when Hash then node.key?(name) ? [node[name]] : []
        when Array then node.flat_map { |item| captures(item, name) }
        else []
        end
      end

      def one(node, name)
        found = captures(node, name)
        malformed(name) unless found.size == 1
        found.first
      end

      def decode_document(shape)
        document = one(shape, :document)
        Document.new(
          dialect: slice_text(one(document, :dialect)),
          version: decode_string(one(document, :version)),
          fields: decode_fields(one(document, :fields))
        )
      end

      def decode_fields(node)
        return [] if slice?(node)

        captures(node, :field).map { |body| decode_field(body) }
      end

      def decode_field(body)
        malformed(:field) unless body.is_a?(Hash)

        [decode_token(body[:key]), decode_value(body)]
      end

      def decode_value(node)
        malformed(:value) unless node.is_a?(Hash)

        capture = VALUE_CAPTURES.find { |name| node.key?(name) }
        malformed(:value) unless capture
        decode_capture(capture, node[capture])
      end

      def decode_capture(capture, node)
        case capture
        when :str then decode_string(node)
        when :num then decode_number(node)
        when :bool then node.to_s == 'true'
        when :null then nil
        when :word then Word.new(text: slice_text(node))
        when :list then decode_list(node)
        when :map then MapValue.new(fields: decode_fields(node))
        when :call then decode_call(node)
        when :form then decode_form(node)
        end
      end

      def decode_list(node)
        return [] if slice?(node)

        captures(node, :item).map { |item| decode_value(item) }
      end

      def decode_call(node)
        Call.new(name: slice_text(one(node, :name)),
                 args: captures(node, :arg).map { |arg| decode_value(arg) })
      end

      def decode_form(node)
        Form.new(name: slice_text(one(node, :name)),
                 fields: captures(node, :field).map { |body| decode_field(body) })
      end

      def slice_text(node)
        malformed(:slice) unless slice?(node)
        node.to_s
      end

      def decode_token(node)
        text = slice_text(node)
        text.start_with?('"') ? unescape_string(text, node.offset) : text
      end

      def decode_string(node)
        unescape_string(slice_text(node), node.offset)
      end

      def decode_number(node)
        text = slice_text(node)
        text.match?(/[.eE]/) ? Float(text) : Integer(text, 10)
      rescue ArgumentError
        raise escape_error(node.offset, "invalid number `#{text}`")
      end

      def unescape_string(raw, offset)
        malformed(:string) unless raw.start_with?('"')
        chars = raw.chars
        out = +''
        index = 1
        while index < chars.length
          char = chars[index]
          index += 1
          case char
          when '"'
            return out
          when '\\'
            index = unescape_escape(chars, index, offset, out)
          else
            raise escape_error(offset, 'control character in string') if char.ord < 0x20

            out << char
          end
        end
        raise escape_error(offset, 'unterminated string')
      end

      def unescape_escape(chars, index, offset, out)
        escaped = chars[index]
        raise escape_error(offset, 'unterminated escape') if escaped.nil?

        index += 1
        case escaped
        when '"' then out << '"'
        when '\\' then out << '\\'
        when '/' then out << '/'
        when 'b' then out << "\b"
        when 'f' then out << "\f"
        when 'n' then out << "\n"
        when 'r' then out << "\r"
        when 't' then out << "\t"
        when 'u' then index = unescape_unicode(chars, index, offset, out)
        else raise escape_error(offset, "unknown escape `\\#{escaped}`")
        end
        index
      end

      def unescape_unicode(chars, index, offset, out)
        code, index = read_hex4(chars, index, offset)
        if code.between?(0xD800, 0xDBFF)
          unless chars[index] == '\\' && chars[index + 1] == 'u'
            raise escape_error(offset, 'unpaired high surrogate')
          end

          low, index = read_hex4(chars, index + 2, offset)
          unless low.between?(0xDC00, 0xDFFF)
            raise escape_error(offset, 'invalid low surrogate')
          end

          code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
        end
        out << code.chr(Encoding::UTF_8)
        index
      rescue RangeError
        raise escape_error(offset, 'invalid unicode escape')
      end

      def read_hex4(chars, index, offset)
        value = 0
        4.times do
          char = chars[index]
          raise escape_error(offset, 'incomplete unicode escape') if char.nil?
          unless char.match?(/\A[0-9a-fA-F]\z/)
            raise escape_error(offset, 'invalid hex digit in unicode escape')
          end

          value = (value * 16) + char.to_i(16)
          index += 1
        end
        [value, index]
      end

      def escape_error(offset, message)
        line, column = ModelLanguage.line_column(@source, offset)
        LanguageError.new(message, line: line, column: column)
      end
    end
  end
end
