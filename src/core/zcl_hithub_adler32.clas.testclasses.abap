CLASS ltcl_test DEFINITION FOR TESTING DURATION SHORT RISK LEVEL HARMLESS FINAL.

  PRIVATE SECTION.
    METHODS sums_short_data FOR TESTING RAISING cx_static_check.
    METHODS sums_across_blocks FOR TESTING RAISING cx_static_check.

    "! Checks the checksum of a byte pattern that is repeated.
    METHODS check
      IMPORTING
        iv_pattern  TYPE string
        iv_times    TYPE i
        iv_expected TYPE string.

ENDCLASS.

CLASS ltcl_test IMPLEMENTATION.

  METHOD check.
    DATA lv_data TYPE xstring.

    lv_data = repeat( val = iv_pattern occ = iv_times ).
    cl_abap_unit_assert=>assert_equals(
      act = |{ zcl_hithub_adler32=>calculate( lv_data ) }|
      exp = iv_expected
      msg = |{ iv_times } times { iv_pattern }| ).
  ENDMETHOD.

  METHOD sums_short_data.
    check( iv_pattern = 'FF' iv_times = 0 iv_expected = '00000001' ).
    check( iv_pattern = 'FF' iv_times = 1 iv_expected = '01000100' ).
    check( iv_pattern = 'FF' iv_times = 2 iv_expected = '02FF01FF' ).
    check( iv_pattern = '616263' iv_times = 1 iv_expected = '024D0127' ).
  ENDMETHOD.

  METHOD sums_across_blocks.
    " The sums are largest for FF, and must not overflow within a block.
    check( iv_pattern = 'FF' iv_times = 3799 iv_expected = '0D27C8FC' ).
    check( iv_pattern = 'FF' iv_times = 3800 iv_expected = 'D722C9FB' ).
    check( iv_pattern = 'FF' iv_times = 3801 iv_expected = 'A22BCAFA' ).
    check( iv_pattern = 'FF' iv_times = 7600 iv_expected = '74FC9404' ).
    check( iv_pattern = 'FF' iv_times = 11401 iv_expected = '388B5F0C' ).
    check( iv_pattern = '01FE80' iv_times = 3000 iv_expected = 'B8A08948' ).
  ENDMETHOD.

ENDCLASS.
