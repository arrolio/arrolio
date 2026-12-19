# frozen_string_literal: true

module Arrolio
  module ModelLanguage
    # Recursive-descent parser for the shared model language grammar.
    # Mirrors the Rust crate's syntax::Parser.
    class Parser
      def initialize(source)
        @source = source
        @tokens = Lexer.new(source).tokenize
        @pos = 0
      end

      def parse
        parse_document
      end

      private

      def current
        @tokens[@pos]
      end

      def peek_type
        current&.first
      end

      def advance
        token = current
        @pos += 1 if token
        token
      end

      def here_offset
        token = current || @tokens.last
        token ? token[2] : 0
      end

      def syntax_error(offset, message)
        line, column = ModelLanguage.line_column(@source, offset)
        LanguageError.new(message, line: line, column: column)
      end

      def parse_document
        offset = here_offset
        dialect_token = advance
        unless dialect_token && dialect_token[0] == :ident
          raise syntax_error(offset, 'expected dialect (psm or pps)')
        end
        dialect = dialect_token[1]
        offset = here_offset
        version_token = advance
        unless version_token && version_token[0] == :string
          raise syntax_error(offset, 'expected quoted schema version')
        end
        version = version_token[1]
        offset = here_offset
        unless advance&.first == :lbrace
          raise syntax_error(offset, 'expected `{`')
        end
        fields = parse_fields
        if (trailing = current)
          raise syntax_error(trailing[2], 'unexpected trailing tokens after document')
        end

        Document.new(dialect: dialect, version: version, fields: fields)
      end

      def parse_fields
        fields = []
        loop do
          if peek_type == :rbrace
            advance
            break
          end
          if current.nil?
            raise syntax_error(here_offset, 'unterminated block, expected `}`')
          end

          fields << parse_field
          advance if peek_type == :comma
        end
        fields
      end

      def parse_field
        offset = here_offset
        key_token = advance
        unless key_token && [:ident, :string].include?(key_token[0])
          raise syntax_error(offset, 'expected field name')
        end
        key = key_token[1]
        offset = here_offset
        unless advance&.first == :colon
          raise syntax_error(offset, "expected `:` after `#{key}`")
        end
        [key, parse_value]
      end

      def parse_value
        offset = here_offset
        token = advance
        raise syntax_error(offset, 'expected a value') if token.nil?

        case token[0]
        when :string then token[1]
        when :number then token[1]
        when :lbracket then parse_list
        when :lbrace then MapValue.new(fields: parse_fields)
        when :ident then parse_ident_value(token[1])
        else raise syntax_error(offset, 'expected a value')
        end
      end

      def parse_list
        items = []
        loop do
          if peek_type == :rbracket
            advance
            break
          end
          if current.nil?
            raise syntax_error(here_offset, 'unterminated list, expected `]`')
          end

          items << parse_value
          advance if peek_type == :comma
        end
        items
      end

      def parse_ident_value(word)
        case word
        when 'true' then return true
        when 'false' then return false
        when 'null' then return nil
        end
        return parse_call(word) if peek_type == :lparen
        if peek_type == :lbrace
          advance
          return Form.new(name: word, fields: parse_fields)
        end

        Word.new(text: word)
      end

      def parse_call(word)
        advance
        args = []
        loop do
          if peek_type == :rparen
            advance
            break
          end
          if current.nil?
            raise syntax_error(here_offset, 'unterminated call, expected `)`')
          end

          args << parse_value
          advance if peek_type == :comma
        end
        Call.new(name: word, args: args)
      end
    end
  end
end
