# frozen_string_literal: true

module Arrolio
  # Paged Stream Model — the layout model / IR between the engine and
  # every renderer. See schemas/psm.schema.json for the contract.
  module Psm
    SCHEMA = 'arrolio.psm'
    SCHEMA_VERSION = '0.1.0'

    autoload :Point, 'arrolio/psm/model'
    autoload :Size, 'arrolio/psm/model'
    autoload :Rect, 'arrolio/psm/model'
    autoload :ImageRef, 'arrolio/psm/model'
    autoload :DocumentInfo, 'arrolio/psm/model'
    autoload :CharacterGrid, 'arrolio/psm/model'
    autoload :RunDecoration, 'arrolio/psm/model'
    autoload :TextRun, 'arrolio/psm/model'
    autoload :Line, 'arrolio/psm/model'
    autoload :TextBlock, 'arrolio/psm/model'
    autoload :Image, 'arrolio/psm/model'
    autoload :Path, 'arrolio/psm/model'
    autoload :PathCommand, 'arrolio/psm/model'
    autoload :Group, 'arrolio/psm/model'
    autoload :Region, 'arrolio/psm/model'
    autoload :Page, 'arrolio/psm/model'
    autoload :Fragment, 'arrolio/psm/model'
    autoload :Stream, 'arrolio/psm/model'
    autoload :BoxRef, 'arrolio/psm/model'
    autoload :StructNode, 'arrolio/psm/model'
    autoload :AnchorSource, 'arrolio/psm/model'
    autoload :Anchor, 'arrolio/psm/model'
    autoload :PlacedAnnotation, 'arrolio/psm/model'
    autoload :LayoutDocument, 'arrolio/psm/model'
    autoload :Diagnostic, 'arrolio/psm/model'
    autoload :Emitter, 'arrolio/psm/emitter'
    autoload :Serializer, 'arrolio/psm/serializer'
    autoload :Language, 'arrolio/psm/language'
  end
end
