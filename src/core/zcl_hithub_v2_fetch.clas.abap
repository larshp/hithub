CLASS zcl_hithub_v2_fetch DEFINITION
  PUBLIC FINAL CREATE PUBLIC.

  PUBLIC SECTION.
    TYPES:
      ty_lines TYPE STANDARD TABLE OF string WITH EMPTY KEY,
      BEGIN OF ty_request,
        wants           TYPE ty_lines,
        haves           TYPE ty_lines,
        shallows        TYPE ty_lines,
        features        TYPE ty_lines,
        deepen          TYPE abap_bool,
        depth           TYPE int8,
        deepen_relative TYPE abap_bool,
        deepen_since    TYPE int8,
        deepen_not      TYPE ty_lines,
        omit_blobs      TYPE abap_bool,
        saw_done        TYPE abap_bool,
        valid           TYPE abap_bool,
      END OF ty_request.

    CLASS-METHODS parse
      IMPORTING
        iv_data           TYPE xstring
      RETURNING
        VALUE(rs_request) TYPE ty_request.

    CLASS-METHODS build_response
      IMPORTING
        iv_pack            TYPE xstring
      RETURNING
        VALUE(rv_response) TYPE xstring.

    CLASS-METHODS build_shallow_info
      IMPORTING
        it_shallows        TYPE ty_lines
        it_unshallows      TYPE ty_lines
      RETURNING
        VALUE(rv_response) TYPE xstring.

    "! Without a common commit the response ends here, otherwise the packfile
    "! section follows.
    CLASS-METHODS build_acknowledgments
      IMPORTING
        it_common_haves    TYPE ty_lines
      RETURNING
        VALUE(rv_response) TYPE xstring.

  PRIVATE SECTION.
    "! Returns zero for anything but a positive number.
    CLASS-METHODS positive_number
      IMPORTING
        iv_text          TYPE string
      RETURNING
        VALUE(rv_number) TYPE int8.

ENDCLASS.

CLASS zcl_hithub_v2_fetch IMPLEMENTATION.

  METHOD parse.
    DATA lv_remaining TYPE xstring.
    DATA lv_line TYPE string.
    DATA lv_command TYPE string.
    DATA lv_argument TYPE string.
    DATA lv_last_offset TYPE i.
    DATA lv_first TYPE abap_bool.
    DATA ls_packet TYPE zcl_hithub_pkt_line_codec=>ty_packet.

    CLEAR rs_request.
    lv_remaining = iv_data.
    ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_remaining ).
    IF ls_packet-valid = abap_false OR ls_packet-kind <> 'data'.
      RETURN.
    ENDIF.
    lv_line = cl_abap_codepage=>convert_from( source = ls_packet-payload ).
    lv_last_offset = strlen( lv_line ) - 1.
    IF lv_last_offset >= 0 AND lv_line+lv_last_offset(1) = cl_abap_char_utilities=>newline.
      lv_line = lv_line+0(lv_last_offset).
    ENDIF.
    IF lv_line IS INITIAL.
      RETURN.
    ENDIF.
    IF lv_line <> 'command=fetch'.
      RETURN.
    ENDIF.
    lv_remaining = lv_remaining+ls_packet-consumed_bytes.
    ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_remaining ).
    IF ls_packet-valid = abap_false.
      RETURN.
    ENDIF.
    IF ls_packet-kind = 'data'.
      lv_line = cl_abap_codepage=>convert_from( source = ls_packet-payload ).
      lv_last_offset = strlen( lv_line ) - 1.
      IF lv_last_offset >= 0 AND lv_line+lv_last_offset(1) = cl_abap_char_utilities=>newline.
        lv_line = lv_line+0(lv_last_offset).
      ENDIF.
      IF lv_line IS INITIAL.
        RETURN.
      ENDIF.
      IF lv_line NP 'agent=*'.
        RETURN.
      ENDIF.
      lv_remaining = lv_remaining+ls_packet-consumed_bytes.
      ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_remaining ).
      IF ls_packet-valid = abap_false.
        RETURN.
      ENDIF.
    ENDIF.
    IF ls_packet-kind <> 'delim'.
      RETURN.
    ENDIF.
    lv_remaining = lv_remaining+ls_packet-consumed_bytes.
    lv_first = abap_true.

    WHILE xstrlen( lv_remaining ) > 0.
      ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_remaining ).
      IF ls_packet-valid = abap_false.
        CLEAR rs_request.
        RETURN.
      ENDIF.
      IF ls_packet-kind = 'flush'.
        lv_remaining = lv_remaining+ls_packet-consumed_bytes.
        EXIT.
      ENDIF.
      IF ls_packet-kind <> 'data'.
        CLEAR rs_request.
        RETURN.
      ENDIF.
      lv_line = cl_abap_codepage=>convert_from( source = ls_packet-payload ).
      lv_last_offset = strlen( lv_line ) - 1.
      IF lv_last_offset >= 0 AND lv_line+lv_last_offset(1) = cl_abap_char_utilities=>newline.
        lv_line = lv_line+0(lv_last_offset).
      ENDIF.
      IF lv_line IS INITIAL.
        CLEAR rs_request.
        RETURN.
      ENDIF.
      CLEAR: lv_command, lv_argument.
      SPLIT lv_line AT space INTO lv_command lv_argument.
      CASE lv_command.
        WHEN 'want'.
          IF zcl_hithub_oid_validator=>is_valid(
              iv_algorithm = 'sha1' iv_oid = lv_argument ) = abap_false.
            CLEAR rs_request.
            RETURN.
          ENDIF.
          APPEND lv_argument TO rs_request-wants.
        WHEN 'have'.
          IF zcl_hithub_oid_validator=>is_valid(
              iv_algorithm = 'sha1' iv_oid = lv_argument ) = abap_false.
            CLEAR rs_request.
            RETURN.
          ENDIF.
          APPEND lv_argument TO rs_request-haves.
        WHEN 'shallow'.
          IF zcl_hithub_oid_validator=>is_valid(
              iv_algorithm = 'sha1' iv_oid = lv_argument ) = abap_false.
            CLEAR rs_request.
            RETURN.
          ENDIF.
          APPEND lv_argument TO rs_request-shallows.
        WHEN 'deepen'.
          rs_request-deepen = abap_true.
          rs_request-depth = positive_number( lv_argument ).
          IF rs_request-depth = 0.
            CLEAR rs_request.
            RETURN.
          ENDIF.
        WHEN 'deepen-since'.
          rs_request-deepen = abap_true.
          rs_request-deepen_since = positive_number( lv_argument ).
          IF rs_request-deepen_since = 0.
            CLEAR rs_request.
            RETURN.
          ENDIF.
        WHEN 'deepen-not'.
          IF lv_argument IS INITIAL.
            CLEAR rs_request.
            RETURN.
          ENDIF.
          rs_request-deepen = abap_true.
          APPEND lv_argument TO rs_request-deepen_not.
        WHEN 'deepen-relative'.
          IF lv_argument IS NOT INITIAL.
            CLEAR rs_request.
            RETURN.
          ENDIF.
          rs_request-deepen_relative = abap_true.
        WHEN 'filter'.
          IF lv_argument <> 'blob:none'.
            CLEAR rs_request.
            RETURN.
          ENDIF.
          rs_request-omit_blobs = abap_true.
        WHEN 'done'.
          IF lv_argument IS NOT INITIAL.
            CLEAR rs_request.
            RETURN.
          ENDIF.
          rs_request-saw_done = abap_true.
        WHEN 'thin-pack' OR 'ofs-delta' OR 'include-tag' OR 'no-progress'.
          IF lv_argument IS NOT INITIAL.
            CLEAR rs_request.
            RETURN.
          ENDIF.
          APPEND lv_command TO rs_request-features.
        WHEN OTHERS.
          CLEAR rs_request.
          RETURN.
      ENDCASE.
      lv_remaining = lv_remaining+ls_packet-consumed_bytes.
      lv_first = abap_false.
    ENDWHILE.

    IF lines( rs_request-wants ) = 0.
      CLEAR rs_request.
      RETURN.
    ENDIF.
    " A depth cannot be combined with the other ways to cut the history off.
    IF rs_request-depth > 0 AND ( rs_request-deepen_since > 0
        OR rs_request-deepen_not IS NOT INITIAL ).
      CLEAR rs_request.
      RETURN.
    ENDIF.
    rs_request-valid = abap_true.
  ENDMETHOD.

  METHOD positive_number.
    CLEAR rv_number.
    IF iv_text IS INITIAL OR strlen( iv_text ) > 18
        OR iv_text CN '0123456789'.
      RETURN.
    ENDIF.
    rv_number = iv_text.
  ENDMETHOD.

  METHOD build_shallow_info.
    DATA lt_lines TYPE ty_lines.
    DATA lv_line TYPE string.
    DATA lv_oid TYPE string.
    DATA lv_text TYPE xstring.
    DATA lv_packet TYPE xstring.

    CLEAR rv_response.
    APPEND 'shallow-info' TO lt_lines.
    LOOP AT it_shallows INTO lv_oid.
      APPEND |shallow { lv_oid }| TO lt_lines.
    ENDLOOP.
    LOOP AT it_unshallows INTO lv_oid.
      APPEND |unshallow { lv_oid }| TO lt_lines.
    ENDLOOP.
    LOOP AT lt_lines INTO lv_line.
      lv_text = cl_abap_codepage=>convert_to(
        source = lv_line && cl_abap_char_utilities=>newline ).
      lv_packet = zcl_hithub_pkt_line_codec=>encode( lv_text ).
      CONCATENATE rv_response lv_packet INTO rv_response IN BYTE MODE.
    ENDLOOP.
    lv_packet = cl_abap_codepage=>convert_to( source = '0001' ).
    CONCATENATE rv_response lv_packet INTO rv_response IN BYTE MODE.
  ENDMETHOD.

  METHOD build_response.
    DATA lv_text TYPE xstring.
    DATA lv_packet TYPE xstring.
    DATA lv_sideband TYPE xstring.

    CLEAR rv_response.
    IF iv_pack IS INITIAL.
      RETURN.
    ENDIF.
    lv_text = cl_abap_codepage=>convert_to( source = 'packfile' &&
      cl_abap_char_utilities=>newline ).
    lv_packet = zcl_hithub_pkt_line_codec=>encode( lv_text ).
    lv_sideband = zcl_hithub_sideband_output=>build( iv_pack ).
    CONCATENATE lv_packet lv_sideband INTO rv_response IN BYTE MODE.
  ENDMETHOD.

  METHOD build_acknowledgments.
    DATA lv_text TYPE xstring.
    DATA lv_line TYPE string.
    DATA lv_packet TYPE xstring.
    DATA lv_oid TYPE string.

    CLEAR rv_response.
    lv_text = cl_abap_codepage=>convert_to( source = 'acknowledgments' &&
      cl_abap_char_utilities=>newline ).
    lv_packet = zcl_hithub_pkt_line_codec=>encode( lv_text ).
    CONCATENATE rv_response lv_packet INTO rv_response IN BYTE MODE.
    IF it_common_haves IS INITIAL.
      lv_line = 'NAK' && cl_abap_char_utilities=>newline.
      lv_text = cl_abap_codepage=>convert_to( source = lv_line ).
      lv_packet = zcl_hithub_pkt_line_codec=>encode( lv_text ).
      CONCATENATE rv_response lv_packet INTO rv_response IN BYTE MODE.
      lv_packet = zcl_hithub_pkt_line_codec=>flush( ).
    ELSE.
      LOOP AT it_common_haves INTO lv_oid.
        lv_line = |ACK { lv_oid }| && cl_abap_char_utilities=>newline.
        lv_text = cl_abap_codepage=>convert_to( source = lv_line ).
        lv_packet = zcl_hithub_pkt_line_codec=>encode( lv_text ).
        CONCATENATE rv_response lv_packet INTO rv_response IN BYTE MODE.
      ENDLOOP.
      lv_line = 'ready' && cl_abap_char_utilities=>newline.
      lv_text = cl_abap_codepage=>convert_to( source = lv_line ).
      lv_packet = zcl_hithub_pkt_line_codec=>encode( lv_text ).
      CONCATENATE rv_response lv_packet INTO rv_response IN BYTE MODE.
      lv_packet = cl_abap_codepage=>convert_to( source = '0001' ).
    ENDIF.
    CONCATENATE rv_response lv_packet INTO rv_response IN BYTE MODE.
  ENDMETHOD.

ENDCLASS.
