# frozen_string_literal: true

require 'rexml/document'

module Arrolio
  module Frontend
    # XSL-FO 1.1 front end (08): compiles `fo:root` into a LayoutSpec
    # (page masters, regions) plus flowables (blocks and inlines).
    # Every construct without a LayoutSpec equivalent produces a typed
    # diagnostic (ARO-FO-001 element, ARO-FO-002 property, ARO-FO-003
    # vendor extension) — never a silent drop.
    module Fo
      autoload :Compiler, 'arrolio/frontend/fo/compiler'
      autoload :Result, 'arrolio/frontend/fo/result'

      def self.compile(xml)
        Compiler.new.compile(xml)
      end
    end
  end
end
