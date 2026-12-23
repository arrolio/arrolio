# frozen_string_literal: true

require 'rexml/document'

module Arrolio
  module Frontend
    module Fo
      # Compiles an XSL-FO 1.1 document into a LayoutSpec and a flowable
      # stream. Unsupported elements, properties and vendor extensions
      # become typed diagnostics (ARO-FO-001/002/003) in the loss ledger.
      class Compiler
        MM_TO_PT = LayoutSpec::Loader::MM_TO_PT
        CM_TO_PT = LayoutSpec::Loader::CM_TO_PT
        IN_TO_PT = LayoutSpec::Loader::IN_TO_PT
        PC_TO_PT = 12.0
        PX_TO_PT = 0.75

        ALIGNMENTS = {
          'start' => :left, 'left' => :left, 'center' => :center,
          'right' => :right, 'end' => :right, 'justify' => :justify
        }.freeze

        def compile(xml)
          Context.require_main_ractor!('XSL-FO compilation in Frontend::Fo')
          root = parse(xml)
          @templates = {}
          @diagnostics = []
          @flowables = []
          @page_master = nil
          compile_root(root)
          Result.new(
            layout_spec: build_layout_spec,
            flowables: @flowables,
            diagnostics: @diagnostics
          )
        end

        private

        def parse(xml)
          source = xml.respond_to?(:read) ? xml.read : xml.to_s
          document = REXML::Document.new(source)
          root = document.root
          unless root && local_name(root) == 'root'
            raise LayoutError, 'FO front end expects an fo:root document'
          end
          root
        rescue REXML::ParseException => e
          raise LayoutError, "invalid XSL-FO XML: #{e.message.lines.first.to_s.strip}"
        end

        def compile_root(root)
          root.elements.each do |element|
            compile_root_child(element, '/fo:root')
          end
        end

        def compile_root_child(element, path)
          child_path = "#{path}/fo:#{local_name(element)}"
          case local_name(element)
          when 'layout-master-set'
            element.elements.each { |child| compile_master(child, child_path) }
          when 'page-sequence'
            compile_page_sequence(element, child_path)
          when 'declarations'
            diagnose('ARO-FO-001', "Unsupported XSL-FO element <#{element.expanded_name}>",
                     child_path)
          else
            diagnose_unsupported_element(element, child_path)
          end
        end

        def compile_master(element, path)
          if local_name(element) == 'simple-page-master'
            compile_simple_page_master(element, path)
          else
            diagnose_unsupported_element(element, path)
          end
        end

        def compile_simple_page_master(element, path)
          template_name = element.attributes['master-name'] ||
                          "page-#{@templates.length + 1}"
          attrs = {}
          width = length(element.attributes['page-width'])
          height = length(element.attributes['page-height'])
          attrs['page_size'] = [width, height] if width && height
          margins = compile_page_margins(element)
          extents = {}
          element.elements.each do |child|
            compile_region(child, margins, extents, "#{path}/fo:#{local_name(child)}")
          end
          attrs['margins'] = margins
          attrs['region_extents'] = extents unless extents.empty?
          check_properties(element,
                           ['master-name', 'page-width', 'page-height', 'margin', 'margin-top', 'margin-right',
                            'margin-bottom', 'margin-left'],
                           path)
          @templates[template_name.to_sym] = attrs
        end

        def compile_page_margins(element)
          shorthand = length(element.attributes['margin'])
          ['top', 'right', 'bottom', 'left'].each_with_object({}) do |side, margins|
            value = length(element.attributes["margin-#{side}"])
            value = shorthand if value.nil?
            margins[side.to_sym] = value || 0.0
          end
        end

        def compile_region(element, margins, extents, path)
          case local_name(element)
          when 'region-body'
            apply_region_body_margins(element, margins)
            check_properties(element,
                             ['region-name', 'margin', 'margin-top', 'margin-right', 'margin-bottom', 'margin-left'],
                             path)
          when 'region-before'
            extents[:before] = length(element.attributes['extent']) || 0.0
            check_properties(element, ['region-name', 'extent'], path)
          when 'region-after'
            extents[:after] = length(element.attributes['extent']) || 0.0
            check_properties(element, ['region-name', 'extent'], path)
          when 'region-start'
            extents[:start] = length(element.attributes['extent']) || 0.0
            check_properties(element, ['region-name', 'extent'], path)
          when 'region-end'
            extents[:end] = length(element.attributes['extent']) || 0.0
            check_properties(element, ['region-name', 'extent'], path)
          else
            diagnose_unsupported_element(element, path)
          end
        end

        def apply_region_body_margins(element, margins)
          shorthand = length(element.attributes['margin'])
          ['top', 'right', 'bottom', 'left'].each do |side|
            value = length(element.attributes["margin-#{side}"])
            value = shorthand if value.nil?
            margins[side.to_sym] += value if value
          end
        end

        def compile_page_sequence(element, path)
          master = element.attributes['master-reference']
          @page_master ||= master if master
          check_properties(element, ['master-reference'], path)
          element.elements.each do |child|
            child_path = "#{path}/fo:#{local_name(child)}"
            if vendor_element?(child)
              diagnose_vendor_element(child, child_path)
            elsif local_name(child) == 'flow' && fo_element?(child)
              compile_flow(child, child_path)
            else
              diagnose_unsupported_element(child, child_path)
            end
          end
        end

        def compile_flow(element, path)
          check_properties(element, ['flow-name'], path)
          element.elements.each do |child|
            child_path = "#{path}/fo:#{local_name(child)}"
            if vendor_element?(child)
              diagnose_vendor_element(child, child_path)
            elsif local_name(child) == 'block' && fo_element?(child)
              @flowables << compile_block(child, child_path)
            else
              diagnose_unsupported_element(child, child_path)
            end
          end
        end

        def compile_block(element, path)
          style = apply_style(element, Style::Definition.new, path)
          runs = []
          collect_inline_runs(element, style, runs, path)
          Flowables::TextFlowable.new(trim_run_edges(runs), style: style)
        end

        def trim_run_edges(runs)
          return runs if runs.empty?

          runs.each_with_index.filter_map do |run, index|
            text = run.text
            text = text.lstrip if index.zero?
            text = text.rstrip if index == runs.length - 1
            next if text.empty?
            next run if text == run.text

            InlineRun.new(text, style: run.style,
                                baseline_shift: run.baseline_shift,
                                font_size_scale: run.font_size_scale,
                                href: run.href)
          end
        end

        def collect_inline_runs(element, style, runs, path)
          element.children.each do |node|
            case node
            when REXML::Text
              text = normalize_inline_text(node.value)
              runs << InlineRun.new(text, style: style) unless text.empty?
            when REXML::Element
              child_path = "#{path}/fo:#{local_name(node)}"
              if vendor_element?(node)
                diagnose_vendor_element(node, child_path)
              elsif local_name(node) == 'inline' && fo_element?(node)
                inline_style = apply_style(node, style, child_path)
                collect_inline_runs(node, inline_style, runs, child_path)
              else
                diagnose_unsupported_element(node, child_path)
              end
            end
          end
        end

        def apply_style(element, style, path)
          updates = {}
          element.attributes.each_attribute do |attribute|
            name = attribute.expanded_name
            next if name.start_with?('xmlns')

            if vendor_extension?(attribute)
              diagnose('ARO-FO-003',
                       "Unsupported XSL-FO vendor extension attribute #{name}", path)
              next
            end

            value = style_value(attribute.name, attribute.value, element, path)
            updates.merge!(value) if value
          end
          updates.empty? ? style : style.with(**updates)
        end

        def style_value(property, raw, element, path)
          case property
          when 'font-family' then { font_name: raw }
          when 'font-size' then length_property(:font_size, property, raw, element, path)
          when 'text-align'
            align = ALIGNMENTS[raw]
            if align
              { align: align }
            else
              diagnose_unsupported_property(property, raw, element, path)
              nil
            end
          when 'color' then { fill_color: raw }
          when 'space-before' then length_property(:margin_top, property, raw, element, path)
          when 'space-after' then length_property(:margin_bottom, property, raw, element, path)
          when 'start-indent' then length_property(:margin_left, property, raw, element, path)
          when 'end-indent' then length_property(:margin_right, property, raw, element, path)
          when 'line-height'
            line_height_value(raw, element, path)
          when 'keep-with-next'
            keyword_value(:keep_with_next, ['always', 'auto'], raw, element, path) do |value|
              value == 'always'
            end
          when 'break-before'
            keyword_value(:page_break_before, ['page', 'auto'], raw, element, path) do |value|
              value == 'page'
            end
          when 'break-after'
            keyword_value(:page_break_after, ['page', 'auto'], raw, element, path) do |value|
              value == 'page'
            end
          else
            diagnose_unsupported_property(property, raw, element, path)
            nil
          end
        end

        def length_property(key, property, raw, element, path)
          value = length(raw)
          return { key => value } if value

          diagnose_unsupported_property(property, raw, element, path)
          nil
        end

        def line_height_value(raw, element, path)
          if raw.match?(/\A[\d.]+\z/)
            { line_spacing: raw.to_f }
          elsif raw == 'normal'
            { line_spacing: 1.2 }
          else
            diagnose_unsupported_property('line-height', raw, element, path)
            nil
          end
        end

        def keyword_value(key, accepted, raw, element, path)
          if accepted.include?(raw)
            { key => yield(raw) }
          else
            diagnose_unsupported_property(key.to_s.tr('_', '-'), raw, element, path)
            nil
          end
        end

        def check_properties(element, allowed, path)
          element.attributes.each_attribute do |attribute|
            name = attribute.expanded_name
            next if name.start_with?('xmlns')

            if vendor_extension?(attribute)
              diagnose('ARO-FO-003',
                       "Unsupported XSL-FO vendor extension attribute #{name}", path)
            elsif !allowed.include?(attribute.name)
              diagnose('ARO-FO-002',
                       "Unsupported XSL-FO property #{attribute.name} " \
                       "on <#{element.expanded_name}>", path)
            end
          end
        end

        def diagnose_unsupported_element(element, path)
          diagnose('ARO-FO-001',
                   "Unsupported XSL-FO element <#{element.expanded_name}>", path)
        end

        def diagnose_vendor_element(element, path)
          diagnose('ARO-FO-003',
                   'Unsupported XSL-FO vendor extension element ' \
                   "<#{element.expanded_name}>", path)
        end

        def diagnose_unsupported_property(property, raw, element, path)
          diagnose('ARO-FO-002',
                   "Unsupported XSL-FO property #{property}=\"#{raw}\" " \
                   "on <#{element.expanded_name}>", path)
        end

        def diagnose(code, message, path)
          @diagnostics << Psm::Diagnostic.new(
            code: code, severity: 'warning', message: message,
            source: { 'stage' => 'frontend-fo', 'path' => path }
          )
        end

        def length(raw)
          return nil if raw.nil?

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

        def normalize_inline_text(raw)
          raw.gsub(/\s+/, ' ')
        end

        def local_name(element)
          element.name
        end

        def fo_element?(element)
          prefix = element.prefix.to_s
          prefix.empty? || prefix == 'fo'
        end

        def vendor_element?(element)
          prefix = element.prefix.to_s
          !prefix.empty? && prefix != 'fo'
        end

        def vendor_extension?(attribute)
          prefix = attribute.prefix.to_s
          !prefix.empty? && prefix != 'fo'
        end

        def build_layout_spec
          raise LayoutError, 'FO front end found no fo:simple-page-master' if @templates.empty?

          default_template = @page_master&.to_sym
          default_template = @templates.keys.first unless @templates.key?(default_template)
          LayoutSpec::Loader.build_from_hash(
            'default_page_template' => default_template,
            'page_templates' => @templates.transform_keys(&:to_s),
            'flows' => { 'body' => { 'region' => 'body' } }
          )
        end
      end
    end
  end
end
