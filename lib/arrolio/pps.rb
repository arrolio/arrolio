# frozen_string_literal: true

module Arrolio
  # Page Presentation Stream — the rendering model. A PPS is a pure
  # lowering of one PSM page (see schemas/pps.schema.json).
  module Pps
    SCHEMA = 'arrolio.pps'
    SCHEMA_VERSION = '0.1.0'

    autoload :PagePresentation, 'arrolio/pps/model'
    autoload :PageRef, 'arrolio/pps/model'
    autoload :Resources, 'arrolio/pps/model'
    autoload :FontResource, 'arrolio/pps/model'
    autoload :ImageResource, 'arrolio/pps/model'
    autoload :ShapeDraw, 'arrolio/pps/model'
    autoload :PathDraw, 'arrolio/pps/model'
    autoload :ImageDraw, 'arrolio/pps/model'
    autoload :GlyphRun, 'arrolio/pps/model'
    autoload :DrawOp, 'arrolio/pps/model'
    autoload :GlyphTextOp, 'arrolio/pps/model'
    autoload :BeginMarkedContentOp, 'arrolio/pps/model'
    autoload :EndMarkedContentOp, 'arrolio/pps/model'
    autoload :BeginAnnotationOp, 'arrolio/pps/model'
    autoload :EndAnnotationOp, 'arrolio/pps/model'
    autoload :Serializer, 'arrolio/pps/serializer'
    autoload :Lowering, 'arrolio/pps/lowering'
    autoload :Language, 'arrolio/pps/language'
  end
end
