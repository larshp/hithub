CLASS ltcl_test DEFINITION FOR TESTING DURATION SHORT RISK LEVEL HARMLESS FINAL.

  PRIVATE SECTION.
    METHODS parses_fetch_request FOR TESTING RAISING cx_static_check.
    METHODS builds_packfile_response FOR TESTING RAISING cx_static_check.
    METHODS builds_acknowledgments FOR TESTING RAISING cx_static_check.
    METHODS parses_deepen_arguments FOR TESTING RAISING cx_static_check.
    METHODS rejects_bad_arguments FOR TESTING RAISING cx_static_check.
    METHODS builds_shallow_info FOR TESTING RAISING cx_static_check.
    METHODS ends_after_nak FOR TESTING RAISING cx_static_check.
    METHODS rejects_invalid_fetch FOR TESTING RAISING cx_static_check.

    "! Sends the arguments the way abapGit does, without trailing newlines.
    METHODS parse
      IMPORTING
        it_arguments      TYPE zcl_hithub_v2_fetch=>ty_lines
      RETURNING
        VALUE(rs_request) TYPE zcl_hithub_v2_fetch=>ty_request
      RAISING
        cx_static_check.

ENDCLASS.

CLASS ltcl_test IMPLEMENTATION.

  METHOD parses_fetch_request.
    DATA lv_data TYPE xstring.
    DATA lv_payload TYPE xstring.
    DATA lv_packet TYPE xstring.
    DATA lv_delim TYPE xstring.
    DATA ls_request TYPE zcl_hithub_v2_fetch=>ty_request.
    DATA lv_oid TYPE string.

    lv_oid = '1111111111111111111111111111111111111111'.
    lv_payload = cl_abap_codepage=>convert_to( source = 'command=fetch' &&
      cl_abap_char_utilities=>newline ).
    lv_packet = zcl_hithub_pkt_line_codec=>encode( lv_payload ).
    CONCATENATE lv_data lv_packet INTO lv_data IN BYTE MODE.
    lv_payload = cl_abap_codepage=>convert_to( source = 'agent=git/2.43.0' ).
    lv_packet = zcl_hithub_pkt_line_codec=>encode( lv_payload ).
    CONCATENATE lv_data lv_packet INTO lv_data IN BYTE MODE.
    lv_delim = cl_abap_codepage=>convert_to( source = '0001' ).
    CONCATENATE lv_data lv_delim INTO lv_data IN BYTE MODE.
    lv_payload = cl_abap_codepage=>convert_to( source = |want { lv_oid }| &&
      cl_abap_char_utilities=>newline ).
    lv_packet = zcl_hithub_pkt_line_codec=>encode( lv_payload ).
    CONCATENATE lv_data lv_packet INTO lv_data IN BYTE MODE.
    lv_payload = cl_abap_codepage=>convert_to( source = 'ofs-delta' &&
      cl_abap_char_utilities=>newline ).
    lv_packet = zcl_hithub_pkt_line_codec=>encode( lv_payload ).
    CONCATENATE lv_data lv_packet INTO lv_data IN BYTE MODE.
    lv_payload = cl_abap_codepage=>convert_to( source = 'done' &&
      cl_abap_char_utilities=>newline ).
    lv_packet = zcl_hithub_pkt_line_codec=>encode( lv_payload ).
    CONCATENATE lv_data lv_packet INTO lv_data IN BYTE MODE.
    lv_packet = zcl_hithub_pkt_line_codec=>flush( ).
    CONCATENATE lv_data lv_packet INTO lv_data IN BYTE MODE.

    ls_request = zcl_hithub_v2_fetch=>parse( lv_data ).
    cl_abap_unit_assert=>assert_true( act = ls_request-valid ).
    cl_abap_unit_assert=>assert_equals(
      act = lines( ls_request-wants )
      exp = 1 ).
    cl_abap_unit_assert=>assert_true( act = ls_request-saw_done ).
    READ TABLE ls_request-features WITH KEY table_line = 'ofs-delta'
      TRANSPORTING NO FIELDS.
    cl_abap_unit_assert=>assert_subrc( ).
  ENDMETHOD.

  METHOD builds_packfile_response.
    DATA lv_pack TYPE xstring.
    DATA lv_response TYPE xstring.
    DATA ls_packet TYPE zcl_hithub_pkt_line_codec=>ty_packet.
    DATA lv_rest TYPE xstring.
    DATA lv_channel TYPE xstring.

    lv_pack = CONV xstring( '5041434B' ).
    lv_response = zcl_hithub_v2_fetch=>build_response( lv_pack ).
    ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_response ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_packet-payload
      exp = cl_abap_codepage=>convert_to(
        source = 'packfile' && cl_abap_char_utilities=>newline ) ).
    lv_rest = lv_response+ls_packet-consumed_bytes.
    ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_rest ).
    lv_channel = CONV xstring( '01' ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_packet-payload
      exp = lv_channel && lv_pack ).
  ENDMETHOD.

  METHOD rejects_invalid_fetch.
    DATA ls_request TYPE zcl_hithub_v2_fetch=>ty_request.

    ls_request = zcl_hithub_v2_fetch=>parse(
      cl_abap_codepage=>convert_to( source = '0004' ) ).
    cl_abap_unit_assert=>assert_false( act = ls_request-valid ).
  ENDMETHOD.

  METHOD parse.
    DATA lt_lines TYPE zcl_hithub_v2_fetch=>ty_lines.
    DATA lv_line TYPE string.
    DATA lv_data TYPE xstring.
    DATA lv_packet TYPE xstring.

    lv_data = zcl_hithub_pkt_line_codec=>encode(
      cl_abap_codepage=>convert_to(
        source = 'command=fetch' && cl_abap_char_utilities=>newline ) ).
    lv_packet = cl_abap_codepage=>convert_to( source = '0001' ).
    CONCATENATE lv_data lv_packet INTO lv_data IN BYTE MODE.
    lt_lines = it_arguments.
    APPEND |want { repeat( val = '1' occ = 40 ) }| TO lt_lines.
    LOOP AT lt_lines INTO lv_line.
      lv_packet = zcl_hithub_pkt_line_codec=>encode(
        cl_abap_codepage=>convert_to( source = lv_line ) ).
      CONCATENATE lv_data lv_packet INTO lv_data IN BYTE MODE.
    ENDLOOP.
    lv_packet = zcl_hithub_pkt_line_codec=>flush( ).
    CONCATENATE lv_data lv_packet INTO lv_data IN BYTE MODE.
    rs_request = zcl_hithub_v2_fetch=>parse( lv_data ).
  ENDMETHOD.

  METHOD parses_deepen_arguments.
    DATA(lv_oid) = repeat( val = '2' occ = 40 ).
    DATA(ls_request) = parse( VALUE #(
      ( |deepen 1| ) ( |deepen-relative| ) ( |filter blob:none| )
      ( |shallow { lv_oid }| ) ) ).
    cl_abap_unit_assert=>assert_true( ls_request-valid ).
    cl_abap_unit_assert=>assert_true( ls_request-deepen ).
    cl_abap_unit_assert=>assert_equals( act = ls_request-depth exp = 1 ).
    cl_abap_unit_assert=>assert_true( ls_request-deepen_relative ).
    cl_abap_unit_assert=>assert_true( ls_request-omit_blobs ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_request-shallows
      exp = VALUE zcl_hithub_v2_fetch=>ty_lines( ( lv_oid ) ) ).

    ls_request = parse( VALUE #(
      ( |deepen-since 1700000000| ) ( |deepen-not refs/heads/main| ) ) ).
    cl_abap_unit_assert=>assert_true( ls_request-valid ).
    cl_abap_unit_assert=>assert_true( ls_request-deepen ).
    cl_abap_unit_assert=>assert_equals( act = ls_request-deepen_since exp = 1700000000 ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_request-deepen_not
      exp = VALUE zcl_hithub_v2_fetch=>ty_lines( ( |refs/heads/main| ) ) ).

    ls_request = parse( VALUE #( ( |done| ) ) ).
    cl_abap_unit_assert=>assert_true( ls_request-valid ).
    cl_abap_unit_assert=>assert_false( ls_request-deepen ).
  ENDMETHOD.

  METHOD rejects_bad_arguments.
    DATA lt_bad TYPE zcl_hithub_v2_fetch=>ty_lines.
    DATA lv_bad TYPE string.
    DATA ls_request TYPE zcl_hithub_v2_fetch=>ty_request.

    lt_bad = VALUE #(
      ( |deepen| ) ( |deepen 0| ) ( |deepen -1| ) ( |deepen x| )
      ( |deepen-since| ) ( |deepen-since soon| ) ( |deepen-not| )
      ( |deepen-relative 1| ) ( |shallow 123| ) ( |filter tree:0| )
      ( |unknown| ) ).
    LOOP AT lt_bad INTO lv_bad.
      ls_request = parse( VALUE #( ( lv_bad ) ) ).
      cl_abap_unit_assert=>assert_false( act = ls_request-valid msg = lv_bad ).
    ENDLOOP.
    ls_request = parse( VALUE #( ( |deepen 1| ) ( |deepen-since 1| ) ) ).
    cl_abap_unit_assert=>assert_false( ls_request-valid ).
  ENDMETHOD.

  METHOD builds_shallow_info.
    DATA(lv_newline) = cl_abap_char_utilities=>newline.
    DATA(lv_oid) = repeat( val = '1' occ = 40 ).
    cl_abap_unit_assert=>assert_equals(
      act = cl_abap_codepage=>convert_from(
        source = zcl_hithub_v2_fetch=>build_shallow_info(
          it_shallows   = VALUE #( ( lv_oid ) )
          it_unshallows = VALUE #( ( lv_oid ) ) ) )
      exp = |0011shallow-info| && lv_newline &&
        |0035shallow { lv_oid }| && lv_newline &&
        |0037unshallow { lv_oid }| && lv_newline && |0001| ).
  ENDMETHOD.

  METHOD ends_after_nak.
    DATA lt_haves TYPE zcl_hithub_v2_fetch=>ty_lines.

    cl_abap_unit_assert=>assert_equals(
      act = cl_abap_codepage=>convert_from(
        source = zcl_hithub_v2_fetch=>build_acknowledgments( lt_haves ) )
      exp = '0014acknowledgments' && cl_abap_char_utilities=>newline &&
        '0008NAK' && cl_abap_char_utilities=>newline && '0000' ).
  ENDMETHOD.

  METHOD builds_acknowledgments.
    DATA lt_haves TYPE zcl_hithub_v2_fetch=>ty_lines.
    DATA lv_response TYPE xstring.
    DATA ls_packet TYPE zcl_hithub_pkt_line_codec=>ty_packet.
    DATA lv_oid TYPE string.
    DATA lv_rest TYPE xstring.
    DATA lv_ack_rest TYPE xstring.

    lv_oid = '1111111111111111111111111111111111111111'.
    APPEND lv_oid TO lt_haves.
    lv_response = zcl_hithub_v2_fetch=>build_acknowledgments( lt_haves ).
    ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_response ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_packet-payload
      exp = cl_abap_codepage=>convert_to(
        source = 'acknowledgments' && cl_abap_char_utilities=>newline ) ).
    lv_rest = lv_response+ls_packet-consumed_bytes.
    ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_rest ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_packet-payload
      exp = cl_abap_codepage=>convert_to(
        source = |ACK { lv_oid }| && cl_abap_char_utilities=>newline ) ).
    lv_ack_rest = lv_rest+ls_packet-consumed_bytes.
    ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_ack_rest ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_packet-payload
      exp = cl_abap_codepage=>convert_to(
        source = 'ready' && cl_abap_char_utilities=>newline ) ).
    lv_ack_rest = lv_ack_rest+ls_packet-consumed_bytes.
    ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_ack_rest ).
    cl_abap_unit_assert=>assert_equals( act = ls_packet-kind exp = 'delim' ).
  ENDMETHOD.

ENDCLASS.
