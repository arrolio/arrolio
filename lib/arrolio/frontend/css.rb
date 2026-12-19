# frozen_string_literal: true

module Arrolio
  module Frontend
    # CSS Paged Media front end (07): compiles `@page` rules and style
    # rules into a LayoutSpec. Unsupported at-rules, selectors and
    # properties become typed diagnostics (ARO-CSS-001/002/003).
    module Css
      autoload :Compiler, 'arrolio/frontend/css/compiler'
      autoload :Result, 'arrolio/frontend/css/result'

      def self.compile(css)
        Compiler.new.compile(css)
      end
    end
  end
end
