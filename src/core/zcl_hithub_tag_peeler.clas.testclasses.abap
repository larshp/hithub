CLASS ltcl_peeler DEFINITION
  FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    CONSTANTS c_repository TYPE string VALUE 'tag-peeler-repository'.
    CONSTANTS c_commit TYPE string VALUE '1111111111111111111111111111111111111111'.

    DATA mo_store TYPE REF TO zif_hithub_object_store.
    DATA mo_peeler TYPE REF TO zcl_hithub_tag_peeler.
    DATA mv_tag TYPE string.
    DATA mt_references TYPE zif_hithub_metadata_store=>ty_references.

    METHODS setup RAISING cx_static_check.
    METHODS peels_nested_tags FOR TESTING RAISING cx_static_check.
    METHODS ignores_other_references FOR TESTING RAISING cx_static_check.
    METHODS adds_lines_to_upload_discovery FOR TESTING RAISING cx_static_check.
    METHODS adds_nothing_to_receive_pack FOR TESTING RAISING cx_static_check.
    METHODS adds_peeled_values_to_ls_refs FOR TESTING RAISING cx_static_check.

    METHODS put_tag
      IMPORTING
        iv_object     TYPE string
        iv_type       TYPE string
      RETURNING
        VALUE(rv_oid) TYPE string
      RAISING
        cx_static_check.

    METHODS reference
      IMPORTING
        iv_name             TYPE string
        iv_oid              TYPE string
      RETURNING
        VALUE(rs_reference) TYPE zif_hithub_metadata_store=>ty_reference.

    METHODS discovery
      IMPORTING
        iv_service     TYPE string
      RETURNING
        VALUE(rv_text) TYPE string
      RAISING
        cx_static_check.
ENDCLASS.

CLASS ltcl_peeler IMPLEMENTATION.

  METHOD setup.
    mo_store = NEW zcl_hithub_local_object_store( ).
    mo_peeler = NEW zcl_hithub_tag_peeler( NEW zcl_hithub_object_reader( mo_store ) ).
    mv_tag = put_tag( iv_object = c_commit iv_type = 'commit' ).
    CLEAR mt_references.
    APPEND reference( iv_name = 'refs/heads/main' iv_oid = c_commit ) TO mt_references.
    APPEND reference( iv_name = 'refs/tags/annotated' iv_oid = mv_tag ) TO mt_references.
    APPEND reference( iv_name = 'refs/tags/light' iv_oid = c_commit ) TO mt_references.
  ENDMETHOD.

  METHOD put_tag.
    DATA ls_tag TYPE zcl_hithub_tag_codec=>ty_tag.
    DATA ls_object TYPE zif_hithub_object_store=>ty_object.

    ls_tag-object = iv_object.
    ls_tag-type = iv_type.
    ls_tag-tag = 'annotated'.
    ls_tag-tagger = 'Alice <alice@example.com> 0 +0000'.
    ls_tag-message = 'tag'.
    ls_object-key-repository_id = c_repository.
    ls_object-key-algorithm = 'sha1'.
    ls_object-type = 'tag'.
    ls_object-payload = zcl_hithub_tag_codec=>encode( ls_tag ).
    ls_object-size = xstrlen( ls_object-payload ).
    ls_object-key-oid = zcl_hithub_object_id=>calculate(
      iv_type = 'tag' iv_payload = ls_object-payload ).
    mo_store->write( ls_object ).
    rv_oid = ls_object-key-oid.
  ENDMETHOD.

  METHOD reference.
    rs_reference-repository_id = c_repository.
    rs_reference-algorithm = 'sha1'.
    rs_reference-name = iv_name.
    rs_reference-oid = iv_oid.
  ENDMETHOD.

  METHOD discovery.
    DATA(lv_body) = zcl_hithub_upload_discovery=>build(
      iv_service       = iv_service
      iv_head_oid      = c_commit
      iv_head_ref      = 'refs/heads/main'
      iv_repository_id = c_repository
      it_references    = mt_references
      io_peeler        = mo_peeler ).
    rv_text = cl_abap_codepage=>convert_from( source = lv_body ).
  ENDMETHOD.

  METHOD peels_nested_tags.
    DATA(lv_outer) = put_tag( iv_object = mv_tag iv_type = 'tag' ).
    cl_abap_unit_assert=>assert_equals(
      act = mo_peeler->peel( reference( iv_name = 'refs/tags/outer' iv_oid = lv_outer ) )
      exp = c_commit ).
  ENDMETHOD.

  METHOD ignores_other_references.
    cl_abap_unit_assert=>assert_initial(
      mo_peeler->peel( reference( iv_name = 'refs/tags/light' iv_oid = c_commit ) ) ).
    cl_abap_unit_assert=>assert_initial(
      mo_peeler->peel( reference( iv_name = 'refs/heads/main' iv_oid = c_commit ) ) ).
  ENDMETHOD.

  METHOD adds_lines_to_upload_discovery.
    DATA(lv_newline) = cl_abap_char_utilities=>newline.
    DATA(lv_text) = discovery( 'git-upload-pack' ).
    " Directly after the tag, and followed by the lightweight tag as it was.
    FIND |{ mv_tag } refs/tags/annotated| && lv_newline &&
      |0044{ c_commit } refs/tags/annotated^| && `{}` && lv_newline &&
      |003d{ c_commit } refs/tags/light| && lv_newline && |0000|
      IN lv_text.
    cl_abap_unit_assert=>assert_subrc( ).
  ENDMETHOD.

  METHOD adds_nothing_to_receive_pack.
    DATA(lv_text) = discovery( 'git-receive-pack' ).
    FIND 'refs/tags/annotated' IN lv_text.
    cl_abap_unit_assert=>assert_subrc( ).
    FIND `^{}` IN lv_text.
    cl_abap_unit_assert=>assert_differs( act = sy-subrc exp = 0 ).
  ENDMETHOD.

  METHOD adds_peeled_values_to_ls_refs.
    DATA(lv_newline) = cl_abap_char_utilities=>newline.
    DATA(lv_text) = cl_abap_codepage=>convert_from(
      source = zcl_hithub_v2_ls_refs=>build(
        iv_repository_id = c_repository
        it_references    = mt_references
        io_peeler        = mo_peeler ) ).
    FIND |{ mv_tag } refs/tags/annotated peeled:{ c_commit }| && lv_newline
      IN lv_text.
    cl_abap_unit_assert=>assert_subrc( ).
    FIND |{ c_commit } refs/tags/light| && lv_newline IN lv_text.
    cl_abap_unit_assert=>assert_subrc( ).
  ENDMETHOD.

ENDCLASS.
