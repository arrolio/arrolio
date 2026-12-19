# frozen_string_literal: true

require 'strscan'

module Arrolio
  module ModelLanguage
    # Tokenizer for the shared model language grammar. Produces tokens as
    # [type, value, offset] triples; punctuation tokens carry nil values.
    class Lexer
      PUNCTUATION = {
        '{' => :lbrace, '}' => :rbrace, '[' => :lbracket, ']' => :rbracket,
        '(' => :lparen, ')' => :rparen, ':' => :colon, ',' => :comma
      }.freeze

      HEX_DIGITS = /\A[0-9A-Fa-f]\z/

      def initialize(source)
        @source = source
        @scanner = StringScanner.new(source)
      end

      def tokenize
        tokens = []
        while (token = next_token)
          tokens << token
        end
        tokens
      end

      def next_token
        skip_trivia
        return nil if @scanner.eos?

        offset = @scanner.pos
        char = @scanner.peek(1)
        if PUNCTUATION.key?(char)
          @scanner.getch
          return [PUNCTUATION[char], nil, offset]
        end
        return [:string, lex_string(offset), offset] if char == '"'
        return [:number, lex_number(offset), offset] if @scanner.match?(/-?[0-9]/)

        word = @scanner.scan(/[A-Za-z_][A-Za-z0-9_.-]*/)
        return [:ident, word, offset] if word

        raise syntax_error(offset, "unexpected character #{char.inspect}")
      end

      private

      def skip_trivia
        loop do
          if @scanner.scan(/[[:space:]]+/)
            next
          elsif @scanner.scan(/#[^\n]*/) || @scanner.scan(%r{//[^\n]*})
            next
          else
            break
          end
        end
      end

      def lex_number(offset)
        text = @scanner.scan(/-?[0-9]+/)
        is_float = false
        if (dot = @scanner.scan('.'))
          is_float = true
          digits = @scanner.scan(/[0-9]+/)
          raise syntax_error(offset, 'expected digit after decimal point') unless digits

          text = "#{text}#{dot}#{digits}"
        end
        if (marker = @scanner.scan(/[eE]/))
          is_float = true
          sign = @scanner.scan(/[+-]?/)
          digits = @scanner.scan(/[0-9]+/)
          raise syntax_error(offset, 'expected exponent digits') unless digits

          text = "#{text}#{marker}#{sign}#{digits}"
        end
        is_float ? float_number(text, offset) : Integer(text, 10)
      end

      def float_number(text, offset)
        value = Float(text)
        raise syntax_error(offset, "non-finite number `#{text}`") unless value.finite?

        value
      rescue ArgumentError
        raise syntax_error(offset, "invalid number `#{text}`")
      end

      def lex_string(offset)
        @scanner.getch
        out = +''
        loop do
          chunk = @scanner.scan(/[^"\\\x00-\x1f]+/)
          out << chunk if chunk
          raise syntax_error(offset, 'unterminated string') if @scanner.eos?

          char = @scanner.getch
          case char
          when '"' then return out
          when '\\' then out << lex_escape(offset)
          else raise syntax_error(offset, 'control character in string')
          end
        end
      end

      def lex_escape(offset)
        raise syntax_error(offset, 'unterminated escape') if @scanner.eos?

        char = @scanner.getch
        case char
        when '"' then '"'
        when '\\' then '\\'
        when '/' then '/'
        when 'b' then "\b"
        when 'f' then "\f"
        when 'n' then "\n"
        when 'r' then "\r"
        when 't' then "\t"
        when 'u' then unicode_escape(offset)
        else raise syntax_error(offset, "unknown escape `\\#{char}`")
        end
      end

      def unicode_escape(offset)
        code = hex4(offset)
        scalar =
          if code.between?(0xD800, 0xDBFF)
            high_surrogate(code, offset)
          else
            code
          end
        if scalar > 0x10FFFF || (scalar.between?(0xDC00, 0xDFFF))
          raise syntax_error(offset, 'invalid unicode escape')
        end
        scalar.chr(Encoding::UTF_8)
      end

      def high_surrogate(code, offset)
        raise syntax_error(offset, 'unpaired high surrogate') unless @scanner.peek(2) == '\\u'

        @scanner.getch
        @scanner.getch
        low = hex4(offset)
        raise syntax_error(offset, 'invalid low surrogate') unless low.between?(0xDC00, 0xDFFF)

        0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
      end

      def hex4(offset)
        value = 0
        4.times do
          raise syntax_error(offset, 'incomplete unicode escape') if @scanner.eos?

          char = @scanner.getch
          raise syntax_error(offset, 'invalid hex digit in unicode escape') unless HEX_DIGITS.match?(char)

          value = (value * 16) + char.to_i(16)
        end
        value
      end

      def syntax_error(offset, message)
        line, column = ModelLanguage.line_column(@source, offset)
        LanguageError.new(message, line: line, column: column)
      end
    end
  end
end
