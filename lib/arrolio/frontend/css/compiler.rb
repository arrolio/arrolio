# frozen_string_literal: true

require 'strscan'

module Arrolio
  module Frontend
    module Css
      # Compiles a CSS Paged Media stylesheet into a LayoutSpec. The first
      # slice maps `@page` rules (size, margins) to page templates and style
      # rules (simple element/class/id selectors) to layout styles.
      # Unsupported at-rules, selectors and properties become typed
      # diagnostics (ARO-CSS-002, ARO-CSS-003, ARO-CSS-001).
      class Compiler
        MM_TO_PT = LayoutSpec::Loader::MM_TO_PT
        CM_TO_PT = LayoutSpec::Loader::CM_TO_PT
        IN_TO_PT = LayoutSpec::Loader::IN_TO_PT
        PC_TO_PT = 12.0
        PX_TO_PT = 0.75

        ALIGNMENTS = {
          'left' => :left, 'right' => :right, 'center' => :center,
          'justify' => :justify, 'start' => :left, 'end' => :right
        }.freeze

        PAGE_SIZES = { 'a4' => 'A4', 'letter' => 'LETTER' }.freeze

        SELECTOR = /\A(?:[A-Za-z][A-Za-z0-9_-]*|\.[A-Za-z_][A-Za-z0-9_-]*|#[A-Za-z_][A-Za-z0-9_-]*)\z/

        def compile(css)
          @templates = {}
          @styles = {}
          @diagnostics = []
          parse_rules(strip_comments(css.to_s))
          Result.new(layout_spec: build_layout_spec, diagnostics: @diagnostics)
        end

        private

        def strip_comments(css)
          css.gsub(%r{/\*.*?\*/}m, '')
        end

        def parse_rules(text)
          scanner = StringScanner.new(text)
          until scanner.eos?
            scanner.skip(/\s+/)
            break if scanner.eos?

            if scanner.scan(/@([A-Za-z-]+)/)
              parse_at_rule(scanner, scanner[1].downcase)
            else
              parse_qualified_rule(scanner)
            end
          end
        end

        def parse_at_rule(scanner, name)
          prelude = scanner.scan(/[^{;]*/).to_s.strip
          if scanner.scan(';')
            at_rule(name, prelude, nil)
          elsif scanner.scan('{')
            at_rule(name, prelude, scan_block(scanner))
          else
            diagnostic('ARO-CSS-002', "Unterminated @#{name} rule")
          end
        end

        def parse_qualified_rule(scanner)
          selector_text = scanner.scan(/[^{}]*/).to_s.strip
          unless scanner.scan('{')
            unless selector_text.empty?
              diagnostic('ARO-CSS-003', "Malformed CSS rule: #{selector_text}")
            end
            return
          end
          qualified_rule(selector_text, scan_block(scanner))
        end

        def scan_block(scanner)
          depth = 1
          start = scanner.pos
          until scanner.eos?
            if scanner.scan(/[^{}]+/)
              next
            elsif scanner.scan('{')
              depth += 1
            else
              scanner.scan('}')
              depth -= 1
              return scanner.string[start...(scanner.pos - 1)] if depth.zero?
            end
          end
          diagnostic('ARO-CSS-002', 'Unterminated CSS block')
          scanner.string[start..]
        end

        def at_rule(name, prelude, body)
          if name == 'page'
            page_rule(prelude, body)
          else
            diagnostic('ARO-CSS-002', "Unsupported CSS at-rule @#{name}")
          end
        end

        def page_rule(prelude, body)
          template_name = page_template_name(prelude)
          return unless template_name

          attrs = @templates[template_name] || {}
          declarations, nested = split_page_body(body.to_s)
          nested.each do |name|
            diagnostic('ARO-CSS-002', "Unsupported CSS at-rule @#{name} inside @page")
          end
          declarations.each { |prop, value| apply_page_declaration(attrs, prop, value) }
          @templates[template_name] = attrs
        end

        def page_template_name(prelude)
          text = prelude.to_s.strip
          return :body if text.empty?

          if text.match?(/\A[A-Za-z][A-Za-z0-9_-]*\z/)
            text.to_sym
          else
            diagnostic('ARO-CSS-003', "Unsupported @page selector #{text}")
            nil
          end
        end

        def split_page_body(body)
          declarations = []
          nested = []
          scanner = StringScanner.new(body)
          until scanner.eos?
            scanner.skip(/\s+/)
            break if scanner.eos?

            if scanner.scan(/@([A-Za-z-]+)/)
              nested << scanner[1].downcase
              scanner.scan(/[^{;]*/)
              if scanner.scan('{')
                skip_braced(scanner)
              else
                scanner.scan(';')
              end
            else
              chunk = scanner.scan(/[^;]+/).to_s.strip
              declarations << split_declaration(chunk) unless chunk.empty?
              scanner.scan(';')
            end
          end
          [declarations.compact, nested]
        end

        def skip_braced(scanner)
          depth = 1
          until scanner.eos?
            if scanner.scan(/[^{}]+/)
              next
            elsif scanner.scan('{')
              depth += 1
            else
              scanner.scan('}')
              depth -= 1
              return if depth.zero?
            end
          end
        end

        def split_declaration(chunk)
          property, value = chunk.split(':', 2)
          return nil if value.nil?

          [property.strip.downcase, value.strip]
        end

        def apply_page_declaration(attrs, property, value)
          case property
          when 'size'
            size = parse_size(value)
            attrs['page_size'] = size if size
          when 'margin', 'margin-top', 'margin-right', 'margin-bottom', 'margin-left'
            margins = attrs['margins'] ||= { top: 0.0, right: 0.0, bottom: 0.0, left: 0.0 }
            apply_margin(margins, property, value)
          else
            diagnostic('ARO-CSS-001', "Unsupported CSS property #{property} in @page")
          end
        end

        def apply_margin(margins, property, value)
          length = length(value)
          unless length
            diagnostic('ARO-CSS-001', "Unsupported CSS length #{value}")
            return
          end
          if property == 'margin'
            %i[top right bottom left].each { |side| margins[side] = length }
          else
            margins[property.delete_prefix('margin-').to_sym] = length
          end
        end

        def parse_size(value)
          tokens = value.split(/\s+/)
          orientation = tokens.delete('landscape') || tokens.delete('portrait')
          if tokens.length == 1
            name = PAGE_SIZES[tokens.first.downcase]
            return size_for(name, orientation) if name
          elsif tokens.length == 2
            width = length(tokens[0])
            height = length(tokens[1])
            return [width, height] if width && height
          end
          diagnostic('ARO-CSS-001', "Unsupported CSS @page size #{value}")
          nil
        end

        def size_for(name, orientation)
          size = LayoutSpec::PageTemplate.const_get(name)
          orientation == 'landscape' ? size.reverse : size
        end

        def qualified_rule(selector_text, body)
          declarations = parse_declarations(body)
          selector_text.split(',').each do |raw_selector|
            selector = raw_selector.strip
            next if selector.empty?

            unless selector.match?(SELECTOR)
              diagnostic('ARO-CSS-003', "Unsupported CSS selector #{selector}")
              next
            end

            style = @styles[selector] ||= {}
            declarations.each do |prop, value|
              apply_style_declaration(style, prop, value, selector)
            end
          end
        end

        def parse_declarations(body)
          body.split(';').filter_map do |chunk|
            declaration = split_declaration(chunk.strip)
            declaration unless chunk.strip.empty?
          end
        end

        def apply_style_declaration(style, property, value, selector)
          case property
          when 'font-family' then style[:font_name] = unquote(value)
          when 'font-size' then apply_length(style, :font_size, value, property, selector)
          when 'color' then style[:fill_color] = value
          when 'text-align'
            align = ALIGNMENTS[value]
            if align
              style[:align] = align
            else
              unsupported(property, value, selector)
            end
          when 'margin-top' then apply_length(style, :margin_top, value, property, selector)
          when 'margin-bottom' then apply_length(style, :margin_bottom, value, property, selector)
          when 'margin-left', 'margin-inline-start'
            apply_length(style, :margin_left, value, property, selector)
          when 'margin-right', 'margin-inline-end'
            apply_length(style, :margin_right, value, property, selector)
          when 'line-height' then apply_line_height(style, value, property, selector)
          when 'break-before' then apply_break(style, :page_break_before, value, property, selector)
          when 'break-after' then apply_break(style, :page_break_after, value, property, selector)
          when 'text-decoration'
            if value == 'underline'
              style[:underline] = true
            else
              unsupported(property, value, selector)
            end
          else
            unsupported(property, value, selector)
          end
        end

        def apply_length(style, key, value, property, selector)
          length = length(value)
          if length
            style[key] = length
          else
            unsupported(property, value, selector)
          end
        end

        def apply_line_height(style, value, property, selector)
          if value.match?(/\A[\d.]+\z/)
            style[:line_spacing] = value.to_f
          elsif value == 'normal'
            style[:line_spacing] = 1.2
          else
            unsupported(property, value, selector)
          end
        end

        def apply_break(style, key, value, property, selector)
          case value
          when 'page' then style[key] = true
          when 'auto' then style[key] = false
          else unsupported(property, value, selector)
          end
        end

        def unquote(value)
          value.gsub(/\A["']|["']\z/, '')
        end

        def unsupported(property, value, selector)
          diagnostic('ARO-CSS-001',
                     "Unsupported CSS property #{property}=#{value} in selector #{selector}")
        end

        def diagnostic(code, message)
          @diagnostics << Psm::Diagnostic.new(
            code: code, severity: 'warning', message: message,
            source: { 'stage' => 'frontend-css' }
          )
        end

        def length(raw)
          text = raw.to_s.strip
          case text
          when /\A(-?[\d.]+)mm\z/ then Regexp.last_match(1).to_f * MM_TO_PT
          when /\A(-?[\d.]+)cm\z/ then Regexp.last_match(1).to_f * CM_TO_PT
          when /\A(-?[\d.]+)in\z/ then Regexp.last_match(1).to_f * IN_TO_PT
          when /\A(-?[\d.]+)pt\z/ then Regexp.last_match(1).to_f
          when /\A(-?[\d.]+)pc\z/ then Regexp.last_match(1).to_f * PC_TO_PT
          when /\A(-?[\d.]+)px\z/ then Regexp.last_match(1).to_f * PX_TO_PT
          when /\A(-?[\d.]+)\z/ then Regexp.last_match(1).to_f
          end
        end

        def build_layout_spec
          if @templates.empty?
            @templates[:body] = {
              'page_size' => 'A4',
              'margins' => { top: 72.0, right: 72.0, bottom: 72.0, left: 72.0 }
            }
          end
          LayoutSpec::Loader.build_from_hash(
            'default_page_template' => @templates.keys.first,
            'page_templates' => @templates.transform_keys(&:to_s),
            'styles' => @styles.transform_keys(&:to_s)
          )
        end
      end
    end
  end
end
