CLASS ltcl_http_settings DEFINITION
  FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    METHODS setup.
    METHODS teardown.
    METHODS leaves_policies_off FOR TESTING RAISING cx_static_check.
    METHODS applies_defaults FOR TESTING RAISING cx_static_check.
    METHODS reads_the_values FOR TESTING RAISING cx_static_check.
    METHODS reads_sizes FOR TESTING RAISING cx_static_check.
    METHODS disables_the_rate_limit FOR TESTING RAISING cx_static_check.

    METHODS size_of
      IMPORTING
        iv_value        TYPE string
      RETURNING
        VALUE(rv_bytes) TYPE int8.

ENDCLASS.

CLASS ltcl_http_settings IMPLEMENTATION.

  METHOD setup.
    zcl_hithub_http_settings=>reset( ).
  ENDMETHOD.

  METHOD teardown.
    zcl_hithub_http_settings=>reset( ).
  ENDMETHOD.

  METHOD size_of.
    zcl_hithub_http_settings=>configure( iv_body_limit = iv_value ).
    rv_bytes = zcl_hithub_http_settings=>body_limit( ).
  ENDMETHOD.

  METHOD leaves_policies_off.
    " An installed service never configures anything.
    cl_abap_unit_assert=>assert_initial(
      act = zcl_hithub_http_settings=>get( ) ).
  ENDMETHOD.

  METHOD applies_defaults.
    zcl_hithub_http_settings=>configure( ).
    DATA(ls_settings) = zcl_hithub_http_settings=>get( ).
    cl_abap_unit_assert=>assert_initial( act = ls_settings-cors_origins ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_settings-cookie_auth
      exp = abap_false ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_settings-csrf_cookie
      exp = 'hithub_csrf' ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_settings-body_limit
      exp = 67108864 ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_settings-rate_limit
      exp = 300 ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_settings-rate_window_ms
      exp = 60000 ).
  ENDMETHOD.

  METHOD reads_the_values.
    DATA lv_origin TYPE string.

    zcl_hithub_http_settings=>configure(
      iv_cors_origins   = ' https://a.test, ,http://b.test:4000 '
      iv_cookie_auth    = 'true'
      iv_csrf_cookie    = 'token'
      iv_rate_limit     = '5'
      iv_rate_window_ms = '1000' ).
    DATA(ls_settings) = zcl_hithub_http_settings=>get( ).
    cl_abap_unit_assert=>assert_equals(
      act = lines( ls_settings-cors_origins )
      exp = 2 ).
    READ TABLE ls_settings-cors_origins INDEX 1 INTO lv_origin.
    cl_abap_unit_assert=>assert_equals(
      act = lv_origin
      exp = 'https://a.test' ).
    READ TABLE ls_settings-cors_origins INDEX 2 INTO lv_origin.
    cl_abap_unit_assert=>assert_equals(
      act = lv_origin
      exp = 'http://b.test:4000' ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_settings-cookie_auth
      exp = abap_true ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_settings-csrf_cookie
      exp = 'token' ).
    cl_abap_unit_assert=>assert_equals( act = ls_settings-rate_limit exp = 5 ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_settings-rate_window_ms
      exp = 1000 ).
  ENDMETHOD.

  METHOD reads_sizes.
    cl_abap_unit_assert=>assert_equals( act = size_of( '512' ) exp = 512 ).
    cl_abap_unit_assert=>assert_equals( act = size_of( '1b' ) exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = size_of( '100 KB' ) exp = 102400 ).
    cl_abap_unit_assert=>assert_equals( act = size_of( '1.5mb' ) exp = 1572864 ).
    cl_abap_unit_assert=>assert_equals(
      act = size_of( '4gb' )
      exp = CONV int8( '4294967296' ) ).
    " A typing mistake must not remove the limit.
    cl_abap_unit_assert=>assert_equals( act = size_of( 'lots' ) exp = 67108864 ).
  ENDMETHOD.

  METHOD disables_the_rate_limit.
    zcl_hithub_http_settings=>configure( iv_rate_limit = '0' ).
    cl_abap_unit_assert=>assert_initial(
      act = zcl_hithub_http_settings=>get( )-rate_limit ).
    zcl_hithub_http_settings=>configure( iv_rate_limit = '-1' ).
    cl_abap_unit_assert=>assert_initial(
      act = zcl_hithub_http_settings=>get( )-rate_limit ).
    zcl_hithub_http_settings=>configure( iv_rate_limit = 'many' ).
    cl_abap_unit_assert=>assert_equals(
      act = zcl_hithub_http_settings=>get( )-rate_limit
      exp = 300 ).
  ENDMETHOD.

ENDCLASS.
