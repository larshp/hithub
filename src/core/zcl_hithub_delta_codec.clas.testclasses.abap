CLASS ltcl_test DEFINITION FOR TESTING DURATION SHORT RISK LEVEL HARMLESS FINAL.

  PRIVATE SECTION.
    METHODS preserves_copy_invariants FOR TESTING RAISING cx_static_check.
    METHODS applies_long_result FOR TESTING RAISING cx_static_check.
    METHODS skips_zero_offset_bytes FOR TESTING RAISING cx_static_check.
    METHODS rejects_bad_delta FOR TESTING RAISING cx_static_check.

ENDCLASS.

CLASS ltcl_test IMPLEMENTATION.

  METHOD preserves_copy_invariants.
    DATA lv_base TYPE xstring.
    DATA lv_delta TYPE xstring.
    DATA lv_result TYPE xstring.

    DO 3 TIMES.
      CASE sy-index.
        WHEN 1.
          lv_base = CONV xstring( '61' ).
          lv_delta = CONV xstring( '01019001' ).
        WHEN 2.
          lv_base = CONV xstring( '6162' ).
          lv_delta = CONV xstring( '02029002' ).
        WHEN 3.
          lv_base = CONV xstring( '616263' ).
          lv_delta = CONV xstring( '03039003' ).
      ENDCASE.
      lv_result = zcl_hithub_delta_codec=>apply(
        iv_base = lv_base iv_delta = lv_delta ).
      cl_abap_unit_assert=>assert_equals( act = lv_result exp = lv_base ).
    ENDDO.
  ENDMETHOD.

  METHOD applies_long_result.
    DATA lv_base TYPE xstring.
    DATA lv_exp TYPE xstring.

    " Both sizes, 200 and 201, take two bytes in the header.
    lv_base = cl_abap_codepage=>convert_to( source = repeat( val = 'ab' occ = 100 ) ).
    lv_exp = cl_abap_codepage=>convert_to(
      source = repeat( val = 'ab' occ = 100 ) && 'Z' ).
    cl_abap_unit_assert=>assert_equals(
      act = zcl_hithub_delta_codec=>apply(
        iv_base = lv_base iv_delta = CONV xstring( 'C801C90190C8015A' ) )
      exp = lv_exp ).
  ENDMETHOD.

  METHOD skips_zero_offset_bytes.
    DATA lv_base TYPE xstring.

    " Offset 65536 is sent as its third byte only.
    lv_base = cl_abap_codepage=>convert_to(
      source = repeat( val = 'a' occ = 65536 ) && 'xyz' ).
    cl_abap_unit_assert=>assert_equals(
      act = zcl_hithub_delta_codec=>apply(
        iv_base = lv_base iv_delta = CONV xstring( '83800403940103' ) )
      exp = CONV xstring( '78797A' ) ).
  ENDMETHOD.

  METHOD rejects_bad_delta.
    DATA lv_base TYPE xstring.
    DATA lv_result TYPE xstring.

    lv_base = cl_abap_codepage=>convert_to( source = 'abcdef' ).
    lv_result = zcl_hithub_delta_codec=>apply(
      iv_base = lv_base iv_delta = CONV xstring( '060A910303910303' ) ).
    cl_abap_unit_assert=>assert_initial( act = lv_result ).
    lv_result = zcl_hithub_delta_codec=>apply(
      iv_base = lv_base iv_delta = CONV xstring( '060381' ) ).
    cl_abap_unit_assert=>assert_initial( act = lv_result ).
    lv_result = zcl_hithub_delta_codec=>apply(
      iv_base = lv_base iv_delta = CONV xstring( '060390' ) ).
    cl_abap_unit_assert=>assert_initial( act = lv_result ).
    lv_result = zcl_hithub_delta_codec=>apply(
      iv_base            = lv_base
      iv_delta           = CONV xstring( '060990030358595A910303' )
      iv_max_result_size = 8 ).
    cl_abap_unit_assert=>assert_initial( act = lv_result ).
    lv_result = zcl_hithub_delta_codec=>apply(
      iv_base = lv_base
      iv_delta = CONV xstring( '060990030358595A910303' )
      iv_delta_depth = 2 iv_max_delta_depth = 1 ).
    cl_abap_unit_assert=>assert_initial( act = lv_result ).
  ENDMETHOD.

ENDCLASS.
