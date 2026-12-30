CLASS zcl_hithub_v2_ls_refs DEFINITION
  PUBLIC FINAL CREATE PUBLIC.

  PUBLIC SECTION.
    TYPES:
      BEGIN OF ty_request,
        ref_prefixes TYPE zcl_hithub_upload_request=>ty_lines,
        symrefs      TYPE abap_bool,
        peel         TYPE abap_bool,
      END OF ty_request.

    CLASS-METHODS parse
      IMPORTING
        iv_data           TYPE xstring
      RETURNING
        VALUE(rs_request) TYPE ty_request.

    "! Peeled values are added when io_peeler is supplied.
    CLASS-METHODS build
      IMPORTING
        iv_repository_id   TYPE string OPTIONAL
        iv_algorithm       TYPE string DEFAULT 'sha1'
        it_references      TYPE zif_hithub_metadata_store=>ty_references
        it_ref_prefixes    TYPE zcl_hithub_upload_request=>ty_lines OPTIONAL
        iv_symrefs         TYPE abap_bool DEFAULT abap_false
        io_peeler          TYPE REF TO zcl_hithub_tag_peeler OPTIONAL
      RETURNING
        VALUE(rv_response) TYPE xstring
      RAISING
        cx_static_check.

ENDCLASS.

CLASS zcl_hithub_v2_ls_refs IMPLEMENTATION.

  METHOD parse.
    DATA lv_remaining TYPE xstring.
    DATA lv_line TYPE string.
    DATA lv_command TYPE string.
    DATA lv_argument TYPE string.
    DATA lv_in_arguments TYPE abap_bool.
    DATA ls_packet TYPE zcl_hithub_pkt_line_codec=>ty_packet.

    CLEAR rs_request.
    lv_remaining = iv_data.
    WHILE xstrlen( lv_remaining ) > 0.
      ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_remaining ).
      IF ls_packet-valid = abap_false OR ls_packet-kind = 'flush'.
        RETURN.
      ENDIF.
      lv_remaining = lv_remaining+ls_packet-consumed_bytes.
      IF ls_packet-kind = 'delim'.
        lv_in_arguments = abap_true.
        CONTINUE.
      ENDIF.
      IF lv_in_arguments = abap_false.
        CONTINUE.
      ENDIF.
      lv_line = cl_abap_codepage=>convert_from( source = ls_packet-payload ).
      REPLACE ALL OCCURRENCES OF cl_abap_char_utilities=>newline
        IN lv_line WITH ''.
      CLEAR: lv_command, lv_argument.
      SPLIT lv_line AT space INTO lv_command lv_argument.
      CASE lv_command.
        WHEN 'symrefs'.
          rs_request-symrefs = abap_true.
        WHEN 'peel'.
          rs_request-peel = abap_true.
        WHEN 'ref-prefix'.
          APPEND lv_argument TO rs_request-ref_prefixes.
      ENDCASE.
    ENDWHILE.
  ENDMETHOD.

  METHOD build.
    DATA lt_references TYPE zif_hithub_metadata_store=>ty_references.
    DATA ls_reference TYPE zif_hithub_metadata_store=>ty_reference.
    DATA lv_prefix TYPE string.
    DATA lv_length TYPE i.
    DATA lv_peeled TYPE string.
    DATA lv_line TYPE string.
    DATA lv_text TYPE xstring.
    DATA lv_packet TYPE xstring.
    DATA lv_matches_prefix TYPE abap_bool.

    CLEAR rv_response.
    lt_references = it_references.
    IF iv_repository_id IS NOT INITIAL.
      lt_references = zcl_hithub_ref_visibility=>filter(
        iv_repository_id = iv_repository_id
        iv_algorithm     = iv_algorithm
        it_references    = it_references ).
    ENDIF.

    LOOP AT lt_references INTO ls_reference.
      IF zcl_hithub_oid_validator=>is_valid(
          iv_algorithm = iv_algorithm iv_oid = ls_reference-oid ) = abap_false.
        CONTINUE.
      ENDIF.
      IF it_ref_prefixes IS NOT INITIAL.
        CLEAR lv_matches_prefix.
        LOOP AT it_ref_prefixes INTO lv_prefix.
          IF lv_prefix IS INITIAL.
            lv_matches_prefix = abap_true.
            EXIT.
          ENDIF.
          " Not CP, which ignores case and treats some characters specially.
          lv_length = strlen( lv_prefix ).
          IF strlen( ls_reference-name ) >= lv_length
              AND ls_reference-name+0(lv_length) = lv_prefix.
            lv_matches_prefix = abap_true.
            EXIT.
          ENDIF.
        ENDLOOP.
        IF lv_matches_prefix = abap_false.
          CONTINUE.
        ENDIF.
      ENDIF.

      lv_line = |{ ls_reference-oid } { ls_reference-name }|.
      IF iv_symrefs = abap_true AND ls_reference-symbolic_target IS NOT INITIAL.
        lv_line = lv_line && | symref-target:{ ls_reference-symbolic_target }|.
      ENDIF.
      IF io_peeler IS BOUND.
        lv_peeled = io_peeler->peel( ls_reference ).
        IF lv_peeled IS NOT INITIAL.
          lv_line = lv_line && | peeled:{ lv_peeled }|.
        ENDIF.
      ENDIF.
      lv_line = lv_line && cl_abap_char_utilities=>newline.
      lv_text = cl_abap_codepage=>convert_to( source = lv_line ).
      lv_packet = zcl_hithub_pkt_line_codec=>encode( lv_text ).
      CONCATENATE rv_response lv_packet INTO rv_response IN BYTE MODE.
    ENDLOOP.

    lv_packet = zcl_hithub_pkt_line_codec=>flush( ).
    CONCATENATE rv_response lv_packet INTO rv_response IN BYTE MODE.
  ENDMETHOD.

ENDCLASS.
