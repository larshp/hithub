CLASS ltcl_request_id DEFINITION
  FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    METHODS keeps_a_plain_token FOR TESTING RAISING cx_static_check.
    METHODS replaces_anything_else FOR TESTING RAISING cx_static_check.

ENDCLASS.

CLASS ltcl_request_id IMPLEMENTATION.

  METHOD keeps_a_plain_token.
    cl_abap_unit_assert=>assert_equals(
      act = zcl_hithub_request_id=>resolve( 'trace-1.a_B' )
      exp = 'trace-1.a_B' ).
  ENDMETHOD.

  METHOD replaces_anything_else.
    DATA(lv_first) = zcl_hithub_request_id=>resolve( '' ).
    DATA(lv_second) = zcl_hithub_request_id=>resolve( 'a b' ).
    DATA(lv_third) = zcl_hithub_request_id=>resolve(
      repeat(
        val = 'a'
        occ = 101 ) ).
    cl_abap_unit_assert=>assert_equals( act = strlen( lv_first ) exp = 36 ).
    cl_abap_unit_assert=>assert_equals( act = strlen( lv_second ) exp = 36 ).
    cl_abap_unit_assert=>assert_equals( act = strlen( lv_third ) exp = 36 ).
    cl_abap_unit_assert=>assert_differs( act = lv_first exp = lv_second ).
  ENDMETHOD.

ENDCLASS.
