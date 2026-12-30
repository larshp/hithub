CLASS ltcl_test DEFINITION FOR TESTING DURATION SHORT RISK LEVEL HARMLESS FINAL.

  PRIVATE SECTION.
    METHODS returns_nak_without_common FOR TESTING RAISING cx_static_check.
    METHODS returns_detailed_ack FOR TESTING RAISING cx_static_check.
    METHODS returns_basic_ack FOR TESTING RAISING cx_static_check.
    METHODS returns_one_basic_ack FOR TESTING RAISING cx_static_check.

ENDCLASS.

CLASS ltcl_test IMPLEMENTATION.

  METHOD returns_nak_without_common.
    DATA ls_request TYPE zcl_hithub_upload_request=>ty_request.
    DATA lt_common TYPE zcl_hithub_upload_request=>ty_lines.
    DATA lv_response TYPE xstring.
    DATA ls_packet TYPE zcl_hithub_pkt_line_codec=>ty_packet.

    APPEND '1111111111111111111111111111111111111111' TO ls_request-wants.
    APPEND '2222222222222222222222222222222222222222' TO ls_request-haves.
    lv_response = zcl_hithub_upload_negotiation=>build(
      is_request = ls_request it_common = lt_common ).
    ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_response ).
    cl_abap_unit_assert=>assert_true( act = ls_packet-valid ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_packet-payload
      exp = cl_abap_codepage=>convert_to(
        source = 'NAK' && cl_abap_char_utilities=>newline ) ).
  ENDMETHOD.

  METHOD returns_detailed_ack.
    DATA ls_request TYPE zcl_hithub_upload_request=>ty_request.
    DATA lt_common TYPE zcl_hithub_upload_request=>ty_lines.
    DATA lv_response TYPE xstring.
    DATA lv_oid TYPE string.

    lv_oid = '2222222222222222222222222222222222222222'.
    APPEND lv_oid TO ls_request-wants.
    APPEND lv_oid TO ls_request-haves.
    APPEND 'multi_ack_detailed' TO ls_request-capabilities.
    APPEND lv_oid TO lt_common.
    lv_response = zcl_hithub_upload_negotiation=>build(
      is_request = ls_request it_common = lt_common ).
    cl_abap_unit_assert=>assert_equals(
      act = cl_abap_codepage=>convert_from( source = lv_response )
      exp = |0038ACK { lv_oid } common| && cl_abap_char_utilities=>newline &&
        |0037ACK { lv_oid } ready| && cl_abap_char_utilities=>newline &&
        |0008NAK| && cl_abap_char_utilities=>newline ).

    ls_request-saw_done = abap_true.
    lv_response = zcl_hithub_upload_negotiation=>build(
      is_request = ls_request it_common = lt_common ).
    cl_abap_unit_assert=>assert_equals(
      act = cl_abap_codepage=>convert_from( source = lv_response )
      exp = |0038ACK { lv_oid } common| && cl_abap_char_utilities=>newline &&
        |0031ACK { lv_oid }| && cl_abap_char_utilities=>newline ).
  ENDMETHOD.

  METHOD returns_one_basic_ack.
    DATA ls_request TYPE zcl_hithub_upload_request=>ty_request.
    DATA lv_response TYPE xstring.

    APPEND '2222222222222222222222222222222222222222' TO ls_request-haves.
    APPEND '3333333333333333333333333333333333333333' TO ls_request-haves.
    lv_response = zcl_hithub_upload_negotiation=>build(
      is_request = ls_request it_common = ls_request-haves ).
    cl_abap_unit_assert=>assert_equals(
      act = cl_abap_codepage=>convert_from( source = lv_response )
      exp = '0031ACK 2222222222222222222222222222222222222222' &&
        cl_abap_char_utilities=>newline ).
  ENDMETHOD.

  METHOD returns_basic_ack.
    DATA ls_request TYPE zcl_hithub_upload_request=>ty_request.
    DATA lt_common TYPE zcl_hithub_upload_request=>ty_lines.
    DATA lv_response TYPE xstring.
    DATA ls_packet TYPE zcl_hithub_pkt_line_codec=>ty_packet.
    DATA lv_oid TYPE string.

    lv_oid = '3333333333333333333333333333333333333333'.
    APPEND lv_oid TO ls_request-wants.
    APPEND lv_oid TO ls_request-haves.
    APPEND lv_oid TO lt_common.
    lv_response = zcl_hithub_upload_negotiation=>build(
      is_request = ls_request it_common = lt_common ).
    ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_response ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_packet-payload
      exp = cl_abap_codepage=>convert_to(
        source = |ACK { lv_oid }| && cl_abap_char_utilities=>newline ) ).
  ENDMETHOD.

ENDCLASS.
