CLASS ltcl_test DEFINITION FOR TESTING DURATION SHORT RISK LEVEL HARMLESS FINAL.

  PRIVATE SECTION.
    METHODS round_trips_raw_deflate FOR TESTING RAISING cx_static_check.
    METHODS reads_abapgit_pack_corpus FOR TESTING RAISING cx_static_check.
    METHODS finds_end_of_foreign_stream FOR TESTING RAISING cx_static_check.
    METHODS skips_checksum_in_data FOR TESTING RAISING cx_static_check.
    METHODS rejects_wrong_checksum FOR TESTING RAISING cx_static_check.
    METHODS rejects_broken_stream FOR TESTING RAISING cx_static_check.
    METHODS read_stream
      IMPORTING
        iv_data          TYPE xstring
      RETURNING
        VALUE(rs_result) TYPE zif_hithub_compression=>ty_stream_result
      RAISING
        cx_static_check.

ENDCLASS.

CLASS ltcl_test IMPLEMENTATION.

  METHOD round_trips_raw_deflate.
    DATA(lo_compression) = NEW zcl_hithub_abap_compression( ).
    DATA lv_raw TYPE xstring.
    DATA lv_compressed TYPE xstring.
    DATA lv_roundtrip TYPE xstring.
    DATA lv_header TYPE xstring.
    DATA ls_stream TYPE zif_hithub_compression=>ty_stream_result.

    lv_raw = cl_abap_codepage=>convert_to( source = 'compression adapter' ).
    lv_compressed = lo_compression->zif_hithub_compression~compress( lv_raw ).
    cl_abap_unit_assert=>assert_not_initial( act = lv_compressed ).
    lv_header = lv_compressed+0(2).
    cl_abap_unit_assert=>assert_equals(
      act = lv_header
      exp = CONV xstring( '789C' ) ).
    lv_roundtrip = lo_compression->zif_hithub_compression~decompress(
      lv_compressed ).
    cl_abap_unit_assert=>assert_equals( act = lv_roundtrip exp = lv_raw ).
    ls_stream = lo_compression->zif_hithub_compression~decompress_stream(
      lv_compressed ).
    cl_abap_unit_assert=>assert_equals( act = ls_stream-raw_data exp = lv_raw ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_stream-consumed_bytes
      exp = xstrlen( lv_compressed ) ).
  ENDMETHOD.

  METHOD read_stream.
    DATA(lo_compression) = NEW zcl_hithub_abap_compression( ).
    rs_result = lo_compression->zif_hithub_compression~decompress_stream( iv_data ).
  ENDMETHOD.

  METHOD finds_end_of_foreign_stream.
    " The text abc stored without compression, which the local compressor does
    " not do, and the start of the next object after it.
    DATA(ls_stream) = read_stream(
      CONV xstring( '7801010300FCFF616263024D0127' && '33789C4B' ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_stream-raw_data
      exp = CONV xstring( '616263' ) ).
    cl_abap_unit_assert=>assert_equals( act = ls_stream-consumed_bytes exp = 14 ).
  ENDMETHOD.

  METHOD skips_checksum_in_data.
    " The stored data starts with the four bytes of its own checksum.
    DATA(ls_stream) = read_stream(
      CONV xstring( '7801010500FAFF04FA017B0004FA017B' ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_stream-raw_data
      exp = CONV xstring( '04FA017B00' ) ).
    cl_abap_unit_assert=>assert_equals( act = ls_stream-consumed_bytes exp = 16 ).
  ENDMETHOD.

  METHOD rejects_wrong_checksum.
    cl_abap_unit_assert=>assert_initial( read_stream(
      CONV xstring( '7801010300FCFF616263024D0128' ) ) ).
  ENDMETHOD.

  METHOD rejects_broken_stream.
    " Block type 3 does not exist.
    cl_abap_unit_assert=>assert_initial( read_stream(
      CONV xstring( '78010700000000000000' ) ) ).
  ENDMETHOD.

  METHOD reads_abapgit_pack_corpus.
    DATA(lo_compression) = NEW zcl_hithub_abap_compression( ).
    DATA lv_pack TYPE xstring.
    DATA lv_body_length TYPE i.
    DATA lv_body TYPE xstring.
    DATA lv_entry TYPE xstring.
    DATA lv_compressed TYPE xstring.
    DATA lv_expected_raw TYPE xstring.
    DATA lv_header TYPE xstring.
    DATA lv_payload TYPE xstring.
    DATA lv_digest TYPE xstring.
    DATA ls_stream TYPE zif_hithub_compression=>ty_stream_result.
    DATA ls_header TYPE zcl_hithub_pack_header=>ty_header.

    lv_pack = CONV xstring(
      '5041434B000000020000000136789C4BCAC94F523063C848CDC9C9E702001DC50414C32ABA73BDEEF306ABCA597B61B1FE3E349320E4' ).
    lv_body_length = xstrlen( lv_pack ) - 20.
    lv_body = lv_pack+0(lv_body_length).
    lv_entry = lv_body+12.
    lv_compressed = lv_entry+1.
    lv_payload = cl_abap_codepage=>convert_to(
      source = |hello{ cl_abap_char_utilities=>newline }| ).
    lv_header = zcl_hithub_object_header=>generate(
      iv_type = 'blob' iv_size = xstrlen( lv_payload ) ).
    CONCATENATE lv_header lv_payload INTO lv_expected_raw IN BYTE MODE.

    ls_header = zcl_hithub_pack_header=>parse( lv_pack ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_header-signature
      exp = 'PACK' ).
    cl_abap_unit_assert=>assert_equals( act = ls_header-version exp = 2 ).
    cl_abap_unit_assert=>assert_equals( act = ls_header-object_count exp = 1 ).
    cl_abap_unit_assert=>assert_true(
      act = zcl_hithub_pack_trailer=>is_valid( lv_pack ) ).

    ls_stream = lo_compression->zif_hithub_compression~decompress_stream(
      lv_compressed ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_stream-raw_data
      exp = lv_expected_raw ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_stream-consumed_bytes
      exp = xstrlen( lv_compressed ) ).

    cl_abap_message_digest=>calculate_hash_for_raw(
      EXPORTING
        if_algorithm   = 'sha1'
        if_data        = lv_expected_raw
      IMPORTING
        ef_hashxstring = lv_digest ).
    cl_abap_unit_assert=>assert_equals(
      act = lv_digest
      exp = CONV xstring(
        'CE013625030BA8DBA906F756967F9E9CA394464A' ) ).
    cl_abap_unit_assert=>assert_equals(
      act = zcl_hithub_object_id=>calculate(
        iv_type = 'blob' iv_payload = lv_payload )
      exp = 'ce013625030ba8dba906f756967f9e9ca394464a' ).
  ENDMETHOD.

ENDCLASS.
