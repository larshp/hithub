CLASS zcl_hithub_tag_peeler DEFINITION
  PUBLIC FINAL CREATE PUBLIC.

  PUBLIC SECTION.
    METHODS constructor
      IMPORTING
        io_reader TYPE REF TO zcl_hithub_object_reader.

    "! Returns the object an annotated tag leads to, through nested tags, and
    "! nothing for a reference that does not point at a tag object.
    METHODS peel
      IMPORTING
        is_reference  TYPE zif_hithub_metadata_store=>ty_reference
      RETURNING
        VALUE(rv_oid) TYPE string
      RAISING
        cx_static_check.

  PRIVATE SECTION.
    DATA mo_reader TYPE REF TO zcl_hithub_object_reader.

ENDCLASS.

CLASS zcl_hithub_tag_peeler IMPLEMENTATION.

  METHOD constructor.
    mo_reader = io_reader.
  ENDMETHOD.

  METHOD peel.
    DATA ls_key TYPE zif_hithub_object_store=>ty_object_key.
    DATA ls_object TYPE zif_hithub_object_store=>ty_object.
    DATA ls_tag TYPE zcl_hithub_tag_codec=>ty_tag.

    CLEAR rv_oid.
    " A branch always points at a commit, so its object need not be read.
    IF is_reference-name = 'HEAD' OR is_reference-name CP 'refs/heads/*'.
      RETURN.
    ENDIF.
    ls_key-repository_id = is_reference-repository_id.
    ls_key-algorithm = is_reference-algorithm.
    ls_key-oid = is_reference-oid.
    DO.
      ls_object = mo_reader->read( ls_key ).
      IF ls_object-type <> 'tag'.
        RETURN.
      ENDIF.
      ls_tag = zcl_hithub_tag_codec=>decode( ls_object-payload ).
      rv_oid = ls_tag-object.
      IF ls_tag-type <> 'tag'.
        RETURN.
      ENDIF.
      ls_key-oid = ls_tag-object.
    ENDDO.
  ENDMETHOD.

ENDCLASS.
