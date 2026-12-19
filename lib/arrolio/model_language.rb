# frozen_string_literal: true

module Arrolio
  # Shared textual syntax for the Arrolio model languages (PSM and PPS):
  # lexer, recursive-descent parser, canonical printer, and value helpers.
  # Bare words and quoted strings both project to JSON strings in the model;
  # bare words are the canonical spelling for enum-like values.
  module ModelLanguage
    autoload :Contract, 'arrolio/model_language/contract'
    autoload :Lexer, 'arrolio/model_language/lexer'
    autoload :Parser, 'arrolio/model_language/parser'
    autoload :Printer, 'arrolio/model_language/printer'

    # Bare word (canonical spelling for enum-like values).
    Word = Struct.new(:text, keyword_init: true)
    # Ordered [key, value] pair list (a map in the model language).
    MapValue = Struct.new(:fields, keyword_init: true)
    # Constructor call, e.g. rect(x, y, width, height).
    Call = Struct.new(:name, :args, keyword_init: true)
    # Named form, e.g. page { id: "p1" }.
    Form = Struct.new(:name, :fields, keyword_init: true)
    # Parsed source document: dialect, version, and ordered fields.
    Document = Struct.new(:dialect, :version, :fields, keyword_init: true)

    module_function

    def parse_document(text)
      Parser.new(text).parse
    end

    def print_document(document)
      Printer.print_document(document)
    end

    def quote(text)
      Printer.quote(text)
    end

    def ident?(text)
      Printer.ident?(text)
    end

    def word_or_quoted(text)
      Printer.word_or_quoted(text)
    end

    def line_column(source, offset)
      prefix = source.byteslice(0, offset) || ''
      line = prefix.count("\n") + 1
      line_start = (prefix.rindex("\n") || -1) + 1
      [line, prefix[line_start..].length + 1]
    end

    def string_value(value, path)
      return value if value.is_a?(String)
      return value.to_s if value.is_a?(Symbol)

      raise LanguageError, "#{path}: expected a string, got #{value.inspect}"
    end

    # Converts a free-form JSON-like value (style, diagnostic source,
    # annotation target) to a canonical sorted map value.
    def sorted_json_value(value)
      case value
      when Hash
        pairs = value.map { |key, item| [key.to_s, item] }.sort_by(&:first)
        MapValue.new(fields: pairs.map { |key, item| [key, sorted_json_value(item)] })
      when Array
        value.map { |item| sorted_json_value(item) }
      when Symbol
        value.to_s
      when String, Integer, Float, true, false, nil
        value
      else
        raise LanguageError, "cannot print value of type #{value.class}"
      end
    end

    def style_value(style, path)
      return nil if style.nil?
      unless style.is_a?(Hash)
        raise LanguageError, "#{path}: expected a style map, got #{style.class}"
      end

      sorted_json_value(style)
    end

    def rect_value(rect, path = 'rect')
      raise_language("#{path}: missing rect") if rect.nil?

      Call.new(name: 'rect', args: [
        float_value(rect.x, "#{path}.x"), float_value(rect.y, "#{path}.y"),
        float_value(rect.width, "#{path}.width"), float_value(rect.height, "#{path}.height")
      ])
    end

    def point_value(point, path = 'point')
      raise_language("#{path}: missing point") if point.nil?

      Call.new(name: 'point', args: [
        float_value(point.x, "#{path}.x"), float_value(point.y, "#{path}.y")
      ])
    end

    def size_value(size, path = 'size')
      raise_language("#{path}: missing size") if size.nil?

      Call.new(name: 'size', args: [
        float_value(size.width, "#{path}.width"), float_value(size.height, "#{path}.height")
      ])
    end

    def grid_value(grid, path = 'character_grid')
      raise_language("#{path}: missing character grid") if grid.nil?

      Call.new(name: 'grid', args: [
        float_value(grid.char_pitch, "#{path}.char_pitch"),
        float_value(grid.line_pitch, "#{path}.line_pitch"),
        integer_value(grid.chars_per_line, "#{path}.chars_per_line"),
        integer_value(grid.lines_per_page, "#{path}.lines_per_page")
      ])
    end

    def range_value(range, path = 'range')
      unless range.is_a?(Array) && range.length == 2
        raise_language("#{path}: expected a 2-element range, got #{range.inspect}")
      end

      Call.new(name: 'range', args: [
        integer_value(range[0], "#{path}[0]"), integer_value(range[1], "#{path}[1]")
      ])
    end

    def path_command_value(command, path = 'path')
      op = command&.op
      raise_language("#{path}: unknown path command `#{op}`") unless ['M', 'L', 'C', 'Q', 'Z'].include?(op)

      points = command.points
      return Call.new(name: op, args: []) if points.nil? || points.empty?

      raise_language("#{path}: path command `Z` takes no points") if op == 'Z'

      args = points.each_with_index.flat_map do |pair, index|
        unless pair.is_a?(Array) && pair.length == 2
          raise_language("#{path}[#{index}]: expected a coordinate pair")
        end
        [float_value(pair[0], "#{path}[#{index}][0]"),
         float_value(pair[1], "#{path}[#{index}][1]")]
      end
      Call.new(name: op, args: args)
    end

    def float_value(value, path)
      unless value.is_a?(Integer) || value.is_a?(Float)
        raise_language("#{path}: expected a number, got #{value.inspect}")
      end

      result = value.to_f
      raise_language("#{path}: non-finite number cannot be printed") unless result.finite?

      result
    end

    def integer_value(value, path)
      raise_language("#{path}: expected an integer, got #{value.inspect}") unless value.is_a?(Integer)

      value
    end

    def raise_language(message)
      raise LanguageError, message
    end
  end
end
