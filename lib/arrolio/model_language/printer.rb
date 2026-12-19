# frozen_string_literal: true

module Arrolio
  module ModelLanguage
    # Canonical printer for the shared model-language AST: 2-space
    # indentation, inline scalars/small lists/maps/calls, and one form or
    # list item per line. Deterministic: printing a model always produces
    # the same text.
    module Printer
      module_function

      def print_document(document)
        out = +''
        out << document.dialect << ' ' << quote(document.version)
        if document.fields.empty?
          out << " {}\n"
        else
          out << " {\n"
          write_fields(document.fields, 1, out)
          out << "}\n"
        end
        out
      end

      def write_fields(fields, indent, out)
        fields.each do |key, value|
          out << ('  ' * indent)
          out << format_key(key)
          out << ': '
          write_value(value, indent, out)
          out << "\n"
        end
      end

      def write_value(value, indent, out)
        if inline?(value)
          out << inline_text(value)
          return
        end

        case value
        when Array
          write_list(value, indent, out)
        when Form
          write_form(value, indent, out)
        when MapValue
          write_map(value, indent, out)
        else
          out << inline_text(value)
        end
      end

      def write_list(items, indent, out)
        out << "[\n"
        items.each_with_index do |item, index|
          out << ('  ' * (indent + 1))
          write_value(item, indent + 1, out)
          out << ',' if index + 1 < items.length
          out << "\n"
        end
        out << ('  ' * indent) << ']'
      end

      def write_form(form, indent, out)
        out << form.name
        return if form.fields.empty?

        out << " {\n"
        write_fields(form.fields, indent + 1, out)
        out << ('  ' * indent) << '}'
      end

      def write_map(map, indent, out)
        out << "{\n"
        write_fields(map.fields, indent + 1, out)
        out << ('  ' * indent) << '}'
      end

      def inline?(value)
        case value
        when String, Integer, Float, true, false, nil, Word
          true
        when Array
          value.all? { |item| inline?(item) }
        when MapValue
          value.fields.all? { |_, item| inline?(item) }
        when Call
          value.args.all? { |arg| inline?(arg) }
        else
          false
        end
      end

      def inline_text(value)
        case value
        when String then quote(value)
        when Integer, Float then number_text(value)
        when true then 'true'
        when false then 'false'
        when nil then 'null'
        when Word then value.text
        when Array then "[#{value.map { |item| inline_text(item) }.join(', ')}]"
        when MapValue then inline_map_text(value)
        when Call then "#{value.name}(#{value.args.map { |arg| inline_text(arg) }.join(', ')})"
        when Form then value.name
        else
          raise LanguageError, "cannot print value of type #{value.class}"
        end
      end

      def inline_map_text(map)
        inner = map.fields.map do |key, item|
          "#{format_key(key)}: #{inline_text(item)}"
        end
        "{#{inner.join(', ')}}"
      end

      def format_key(key)
        key = key.to_s
        if ident?(key) && !['true', 'false', 'null'].include?(key)
          key
        else
          quote(key)
        end
      end

      def ident?(text)
        /\A[A-Za-z_][A-Za-z0-9_.-]*\z/.match?(text)
      end

      def word_or_quoted(text)
        if ident?(text) && !['true', 'false', 'null'].include?(text)
          Word.new(text: text)
        else
          text.to_s
        end
      end

      def number_text(value)
        if value.is_a?(Float)
          raise LanguageError, 'non-finite number cannot be printed' unless value.finite?
        end
        value.to_s
      end

      def quote(text)
        out = +'"'
        text.to_s.each_char do |char|
          out << quote_char(char)
        end
        out << '"'
        out
      end

      def quote_char(char)
        case char
        when '"' then '\\"'
        when '\\' then '\\\\'
        when "\n" then '\\n'
        when "\r" then '\\r'
        when "\t" then '\\t'
        when "\b" then '\\b'
        when "\f" then '\\f'
        else
          char.ord < 0x20 ? format('\\u%04x', char.ord) : char
        end
      end
    end
  end
end
