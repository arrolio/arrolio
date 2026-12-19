# frozen_string_literal: true

module Arrolio
  module ModelLanguage
    # Converts model-language AST values to the JSON contract hashes, and
    # validates contract hashes when building typed models.
    module Contract
      module_function

      # -- AST -> JSON contract --------------------------------------------

      def value_to_json(value, form_to_json)
        case value
        when String then value
        when Word then value.text
        when Integer, Float then value
        when true then true
        when false then false
        when nil then nil
        when Array then value.map { |item| value_to_json(item, form_to_json) }
        when MapValue then map_to_json(value.fields, form_to_json)
        when Call then call_to_json(value.name, value.args)
        when Form then form_to_json.call(value)
        else
          raise LanguageError, "unsupported language value: #{value.class}"
        end
      end

      def map_to_json(fields, form_to_json)
        out = {}
        fields.each do |key, value|
          raise LanguageError, "duplicate field `#{key}`" if out.key?(key)

          out[key] = value_to_json(value, form_to_json)
        end
        out
      end

      def object_from_fields(fields, allowed, form_to_json)
        out = {}
        fields.each do |key, value|
          raise LanguageError, "unknown field `#{key}`" unless allowed.include?(key)
          raise LanguageError, "duplicate field `#{key}`" if out.key?(key)

          out[key] = value_to_json(value, form_to_json)
        end
        out
      end

      def required_field(hash, key)
        return hash[key] if hash.key?(key)

        raise LanguageError, "missing required field `#{key}`"
      end

      def call_to_json(name, args)
        case name
        when 'rect' then rect_call(args)
        when 'point' then point_call(args)
        when 'size' then size_call(args)
        when 'grid' then grid_call(args)
        when 'range' then range_call(args)
        when 'M', 'L', 'C', 'Q' then path_call(name, args)
        when 'Z' then zero_arg_call(name, args)
        else raise LanguageError, "unknown constructor `#{name}`"
        end
      end

      def rect_call(args)
        nums = expect_arity('rect', args, 4)
        { 'x' => nums[0], 'y' => nums[1], 'width' => nums[2], 'height' => nums[3] }
      end

      def point_call(args)
        nums = expect_arity('point', args, 2)
        { 'x' => nums[0], 'y' => nums[1] }
      end

      def size_call(args)
        nums = expect_arity('size', args, 2)
        { 'width' => nums[0], 'height' => nums[1] }
      end

      def grid_call(args)
        nums = expect_arity('grid', args, 4)
        { 'char_pitch' => nums[0], 'line_pitch' => nums[1],
          'chars_per_line' => nums[2], 'lines_per_page' => nums[3] }
      end

      def range_call(args)
        expect_arity('range', args, 2)
      end

      def path_call(name, args)
        unless args.length.even?
          raise LanguageError, "`#{name}` expects coordinate pairs, got #{args.length} arguments"
        end

        { 'op' => name, 'points' => numbers(args, name).each_slice(2).to_a }
      end

      def zero_arg_call(name, args)
        expect_arity(name, args, 0)
        { 'op' => name }
      end

      def expect_arity(name, args, count)
        unless args.length == count
          raise LanguageError, "`#{name}` expects #{count} arguments, got #{args.length}"
        end

        numbers(args, name)
      end

      def numbers(args, name)
        args.map do |arg|
          unless arg.is_a?(Integer) || arg.is_a?(Float)
            raise LanguageError, "`#{name}` expects numeric arguments"
          end

          arg
        end
      end

      # -- Contract hash validation -----------------------------------------

      def expect_hash(value, path)
        return value if value.is_a?(Hash)

        raise LanguageError, "#{path}: expected a map, got #{describe(value)}"
      end

      def expect_array(value, path)
        return value if value.is_a?(Array)

        raise LanguageError, "#{path}: expected a list, got #{describe(value)}"
      end

      def expect_string(value, path)
        return value if value.is_a?(String)

        raise LanguageError, "#{path}: expected a string, got #{describe(value)}"
      end

      def expect_integer(value, path)
        return value if value.is_a?(Integer)

        raise LanguageError, "#{path}: expected an integer, got #{describe(value)}"
      end

      def expect_number(value, path)
        unless value.is_a?(Integer) || value.is_a?(Float)
          raise LanguageError, "#{path}: expected a number, got #{describe(value)}"
        end

        number = value.to_f
        raise LanguageError, "#{path}: non-finite number" unless number.finite?

        number
      end

      def expect_boolean(value, path)
        return value if value == true || value == false

        raise LanguageError, "#{path}: expected a boolean, got #{describe(value)}"
      end

      def expect_enum(value, allowed, path)
        return value if allowed.include?(value)

        raise LanguageError, "#{path}: expected one of #{allowed.join(', ')}, got #{value.inspect}"
      end

      def expect_fields(hash, allowed, path)
        hash.each_key do |key|
          next if allowed.include?(key)

          raise LanguageError, "#{path}: unknown field `#{key}`"
        end
        hash
      end

      def required(hash, key, path)
        return hash[key] if hash.key?(key)

        raise LanguageError, "#{path}: missing required field `#{key}`"
      end

      def optional_string(hash, key, path)
        value = hash[key]
        value.nil? ? nil : expect_string(value, "#{path}.#{key}")
      end

      def optional_integer(hash, key, path)
        value = hash[key]
        value.nil? ? nil : expect_integer(value, "#{path}.#{key}")
      end

      def optional_number(hash, key, path)
        value = hash[key]
        value.nil? ? nil : expect_number(value, "#{path}.#{key}")
      end

      def optional_boolean(hash, key, path)
        value = hash[key]
        value.nil? ? nil : expect_boolean(value, "#{path}.#{key}")
      end

      def optional_enum(hash, key, allowed, path)
        value = hash[key]
        value.nil? ? nil : expect_enum(value, allowed, "#{path}.#{key}")
      end

      def describe(value)
        case value
        when nil then 'null'
        when String then 'a string'
        when Integer then 'an integer'
        when Float then 'a number'
        when true, false then 'a boolean'
        when Hash then 'a map'
        when Array then 'a list'
        else
          value.class.to_s
        end
      end

      # -- Geometry and shared shapes ---------------------------------------

      def read_point(value, path)
        hash = expect_hash(value, path)
        expect_fields(hash, ['x', 'y'], path)
        Psm::Point.new(
          x: expect_number(required(hash, 'x', path), "#{path}.x"),
          y: expect_number(required(hash, 'y', path), "#{path}.y")
        )
      end

      def read_rect(value, path)
        hash = expect_hash(value, path)
        expect_fields(hash, ['x', 'y', 'width', 'height'], path)
        Psm::Rect.new(
          x: expect_number(required(hash, 'x', path), "#{path}.x"),
          y: expect_number(required(hash, 'y', path), "#{path}.y"),
          width: expect_number(required(hash, 'width', path), "#{path}.width"),
          height: expect_number(required(hash, 'height', path), "#{path}.height")
        )
      end

      def read_size(value, path)
        hash = expect_hash(value, path)
        expect_fields(hash, ['width', 'height'], path)
        Psm::Size.new(
          width: expect_number(required(hash, 'width', path), "#{path}.width"),
          height: expect_number(required(hash, 'height', path), "#{path}.height")
        )
      end

      def read_character_grid(value, path)
        hash = expect_hash(value, path)
        expect_fields(hash, ['char_pitch', 'line_pitch', 'chars_per_line', 'lines_per_page'], path)
        Psm::CharacterGrid.new(
          char_pitch: expect_number(required(hash, 'char_pitch', path), "#{path}.char_pitch"),
          line_pitch: expect_number(required(hash, 'line_pitch', path), "#{path}.line_pitch"),
          chars_per_line: expect_integer(required(hash, 'chars_per_line', path),
                                         "#{path}.chars_per_line"),
          lines_per_page: expect_integer(required(hash, 'lines_per_page', path),
                                         "#{path}.lines_per_page")
        )
      end

      def read_range(value, path)
        list = expect_array(value, path)
        unless list.length == 2
          raise LanguageError, "#{path}: expected a 2-element range, got #{list.length} values"
        end

        [expect_integer(list[0], "#{path}[0]"), expect_integer(list[1], "#{path}[1]")]
      end

      def read_image_ref(value, path)
        hash = expect_hash(value, path)
        expect_fields(hash, ['resource', 'alt', 'width', 'height'], path)
        Psm::ImageRef.new(
          resource: expect_string(required(hash, 'resource', path), "#{path}.resource"),
          alt: optional_string(hash, 'alt', path),
          width: optional_number(hash, 'width', path),
          height: optional_number(hash, 'height', path)
        )
      end

      def read_path_commands(value, path)
        list = expect_array(value, path)
        list.each_with_index.map { |item, index| read_path_command(item, "#{path}[#{index}]") }
      end

      def read_path_command(value, path)
        hash = expect_hash(value, path)
        expect_fields(hash, ['op', 'points'], path)
        op = expect_enum(required(hash, 'op', path), ['M', 'L', 'C', 'Q', 'Z'], "#{path}.op")
        points = hash['points']
        points = read_coordinate_pairs(points, "#{path}.points") unless points.nil?
        Psm::PathCommand.new(op: op, points: points)
      end

      def read_coordinate_pairs(value, path)
        list = expect_array(value, path)
        list.each_with_index.map do |pair, index|
          pair_path = "#{path}[#{index}]"
          pair = expect_array(pair, pair_path)
          unless pair.length == 2
            raise LanguageError, "#{pair_path}: expected a coordinate pair, got #{pair.length} values"
          end

          [expect_number(pair[0], "#{pair_path}[0]"), expect_number(pair[1], "#{pair_path}[1]")]
        end
      end

      def read_style(value, path)
        return nil if value.nil?

        normalize_json(expect_hash(value, path))
      end

      def normalize_json(value)
        case value
        when Hash
          value.each_with_object({}) do |(key, item), out|
            out[key.to_s] = normalize_json(item)
          end
        when Array then value.map { |item| normalize_json(item) }
        when Symbol then value.to_s
        else value
        end
      end
    end
  end
end
