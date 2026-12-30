CLASS ltcl_rate_limiter DEFINITION
  FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    METHODS setup.
    METHODS teardown.
    METHODS limits_each_client FOR TESTING RAISING cx_static_check.
    METHODS opens_a_new_window FOR TESTING RAISING cx_static_check.
    METHODS can_be_disabled FOR TESTING RAISING cx_static_check.
    METHODS uses_the_clock FOR TESTING RAISING cx_static_check.

    METHODS check
      IMPORTING
        iv_client             TYPE string DEFAULT 'a'
        iv_now_ms             TYPE int8
      RETURNING
        VALUE(rv_retry_after) TYPE i.

ENDCLASS.

CLASS ltcl_rate_limiter IMPLEMENTATION.

  METHOD setup.
    zcl_hithub_rate_limiter=>reset( ).
  ENDMETHOD.

  METHOD teardown.
    zcl_hithub_rate_limiter=>reset( ).
  ENDMETHOD.

  METHOD check.
    rv_retry_after = zcl_hithub_rate_limiter=>check(
      iv_client    = iv_client
      iv_limit     = 2
      iv_window_ms = 5000
      iv_now_ms    = iv_now_ms ).
  ENDMETHOD.

  METHOD limits_each_client.
    cl_abap_unit_assert=>assert_equals( act = check( iv_now_ms = 1000 ) exp = 0 ).
    cl_abap_unit_assert=>assert_equals( act = check( iv_now_ms = 1001 ) exp = 0 ).
    " 4.5 seconds are left, a client that waits 4 would be refused again.
    cl_abap_unit_assert=>assert_equals( act = check( iv_now_ms = 1500 ) exp = 5 ).
    cl_abap_unit_assert=>assert_equals(
      act = check(
        iv_client = 'b'
        iv_now_ms = 1500 )
      exp = 0 ).
  ENDMETHOD.

  METHOD opens_a_new_window.
    check( iv_now_ms = 1000 ).
    check( iv_now_ms = 1000 ).
    cl_abap_unit_assert=>assert_equals( act = check( iv_now_ms = 5999 ) exp = 1 ).
    cl_abap_unit_assert=>assert_equals( act = check( iv_now_ms = 6000 ) exp = 0 ).
  ENDMETHOD.

  METHOD can_be_disabled.
    DO 5 TIMES.
      cl_abap_unit_assert=>assert_equals(
        act = zcl_hithub_rate_limiter=>check(
          iv_client    = 'a'
          iv_limit     = 0
          iv_window_ms = 5000 )
        exp = 0 ).
    ENDDO.
  ENDMETHOD.

  METHOD uses_the_clock.
    DATA lv_retry_after TYPE i.

    DO 2 TIMES.
      lv_retry_after = zcl_hithub_rate_limiter=>check(
        iv_client    = 'a'
        iv_limit     = 1
        iv_window_ms = 600000 ).
    ENDDO.
    cl_abap_unit_assert=>assert_number_between(
      number = lv_retry_after
      lower  = 500
      upper  = 600 ).
  ENDMETHOD.

ENDCLASS.
