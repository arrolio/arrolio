# frozen_string_literal: true

module Arrolio
  module Frontend
    # CHAM front end (13): parses CHAM annotation entries (a subset of the
    # cham-format text syntax) into Content::Annotation values. Malformed
    # entry lines become typed diagnostics instead of being dropped.
    module Cham
      Parsed = Struct.new(:annotations, :diagnostics, keyword_init: true) do
        def initialize(*)
          super
          self.annotations = Array(annotations).freeze
          self.diagnostics = Array(diagnostics).freeze
          freeze
        end
      end

      TARGET_MARKER = /
        \A(?:
          \{\d+\}
          | @(?:title|full|verse:\d+:\d+(?:-\d+)?|position:\d+:\d+(?:-\d+)?|v:\d+)
          | \[[^\]]*\]
          | \d+\[[^\]]*\]
        )\z
      /x
      BRACKETS = /\[([^\]]*)\]/
      DIRECTIVES = ['contributor', 'role', 'dynasty', 'era', 'era_year', 'iso', 'nature'].freeze

      module_function

      # Parses annotation-entry lines, skipping blank lines, headings,
      # frontmatter and section directives (@contributor: ..., @role: ...).
      def parse_annotations(text)
        annotations = []
        diagnostics = []
        text.to_s.each_line.with_index(1) do |raw_line, line_number|
          line = raw_line.strip
          next if line.empty? || line.start_with?('#', '---')
          next if directive_line?(line)

          entry = parse_entry(line, line_number, diagnostics)
          annotations << entry if entry
        end
        Parsed.new(annotations: annotations, diagnostics: diagnostics)
      end

      def directive_line?(line)
        return false unless line.start_with?('@')

        line.match?(/\A@[a-z_]+:\s/) || DIRECTIVES.include?(line.delete_prefix('@'))
      end

      def parse_entry(line, line_number, diagnostics)
        bracket_start = line.index('[')
        unless bracket_start
          diagnostics << malformed(line_number, 'missing [value] bracket')
          return nil
        end

        head = line[0...bracket_start].split(/\s+/)
        if head.length < 2
          diagnostics << malformed(line_number, 'expected target and kind')
          return nil
        end

        target = head.shift
        kind = head.shift
        unless target.match?(TARGET_MARKER)
          diagnostics << malformed(line_number, "unsupported target #{target}")
          return nil
        end

        params = parse_params(head, line_number, line, diagnostics)
        brackets = line[bracket_start..].scan(BRACKETS).flatten
        if brackets.empty? || brackets.length > 2
          diagnostics << malformed(line_number, 'expected one or two [value] brackets')
          return nil
        end

        headword = brackets.length == 2 ? brackets[0] : nil
        value = brackets.last
        build_annotation(line_number, target, kind, params, headword, value)
      end

      def parse_params(tokens, line_number, _line, diagnostics)
        tokens.each_with_object({}) do |token, params|
          key, raw = token.split(/[=:]/, 2)
          if key.nil? || raw.nil? || key.empty?
            diagnostics << malformed(line_number, "malformed param #{token}")
            next
          end
          params[key] = raw
        end
      end

      def build_annotation(line_number, target, kind, params, headword, value)
        Content::Annotation.new(
          id: "cham-#{line_number}",
          target: target,
          kind: kind,
          params: params,
          headword: headword,
          value: value
        )
      rescue ::Arrolio::ContentError => e
        raise ::Arrolio::ContentError.new(e.message, node: line_number)
      end

      def malformed(line_number, reason)
        Psm::Diagnostic.new(
          code: 'ARO-CONTENT-001', severity: 'warning',
          message: "Malformed CHAM annotation entry on line #{line_number}: #{reason}",
          source: { 'stage' => 'content', 'path' => line_number.to_s }
        )
      end
    end
  end
end
