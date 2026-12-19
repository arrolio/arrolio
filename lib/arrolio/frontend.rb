# frozen_string_literal: true

module Arrolio
  # Front ends compile foreign input syntaxes into the Arrolio model.
  # They are projections: the engine never reads a foreign syntax.
  module Frontend
    autoload :Cham, 'arrolio/frontend/cham'
    autoload :Css, 'arrolio/frontend/css'
    autoload :Fo, 'arrolio/frontend/fo'
  end
end
