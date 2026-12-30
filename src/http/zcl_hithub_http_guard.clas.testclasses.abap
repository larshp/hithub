CLASS ltcl_http_guard DEFINITION
  FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    DATA ms_request TYPE zcl_hithub_http_guard=>ty_request.
    DATA ms_settings TYPE zcl_hithub_http_settings=>ty_settings.

    METHODS setup.
    METHODS teardown.
    METHODS admits_without_settings FOR TESTING RAISING cx_static_check.
    METHODS grants_listed_origins FOR TESTING RAISING cx_static_check.
    METHODS grants_every_origin FOR TESTING RAISING cx_static_check.
    METHODS answers_preflight FOR TESTING RAISING cx_static_check.
    METHODS limits_the_rate FOR TESTING RAISING cx_static_check.
    METHODS never_limits_probes FOR TESTING RAISING cx_static_check.
    METHODS requires_a_csrf_token FOR TESTING RAISING cx_static_check.
    METHODS matches_the_csrf_cookie FOR TESTING RAISING cx_static_check.
    METHODS rejects_large_bodies FOR TESTING RAISING cx_static_check.

    METHODS evaluate
      RETURNING
        VALUE(rs_decision) TYPE zcl_hithub_http_guard=>ty_decision.

    METHODS header
      IMPORTING
        iv_name         TYPE string
      RETURNING
        VALUE(rv_value) TYPE string.

ENDCLASS.

CLASS ltcl_http_guard IMPLEMENTATION.

  METHOD setup.
    zcl_hithub_rate_limiter=>reset( ).
    CLEAR ms_settings.
    CLEAR ms_request.
    ms_request-method = 'GET'.
    ms_request-path = '/api/repos'.
    ms_request-client = '127.0.0.1'.
  ENDMETHOD.

  METHOD teardown.
    zcl_hithub_rate_limiter=>reset( ).
  ENDMETHOD.

  METHOD evaluate.
    rs_decision = zcl_hithub_http_guard=>evaluate(
      is_request  = ms_request
      is_settings = ms_settings ).
  ENDMETHOD.

  METHOD header.
    DATA ls_header TYPE ihttpnvp.

    DATA(ls_decision) = evaluate( ).
    READ TABLE ls_decision-headers INTO ls_header WITH KEY name = iv_name.
    IF sy-subrc = 0.
      rv_value = ls_header-value.
    ENDIF.
  ENDMETHOD.

  METHOD admits_without_settings.
    " What an installed service does: the gateway owns these policies.
    ms_request-method = 'POST'.
    ms_request-origin = 'https://a.test'.
    ms_request-content_length = '999999999'.
    cl_abap_unit_assert=>assert_initial( act = evaluate( ) ).
  ENDMETHOD.

  METHOD grants_listed_origins.
    APPEND 'https://a.test' TO ms_settings-cors_origins.
    cl_abap_unit_assert=>assert_initial(
      act = header( 'Access-Control-Allow-Origin' ) ).
    ms_request-origin = 'https://b.test'.
    cl_abap_unit_assert=>assert_initial(
      act = header( 'Access-Control-Allow-Origin' ) ).
    ms_request-origin = 'https://a.test'.
    cl_abap_unit_assert=>assert_equals(
      act = header( 'Access-Control-Allow-Origin' )
      exp = 'https://a.test' ).
    cl_abap_unit_assert=>assert_equals( act = header( 'Vary' ) exp = 'Origin' ).
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 0 ).
  ENDMETHOD.

  METHOD grants_every_origin.
    APPEND '*' TO ms_settings-cors_origins.
    ms_request-origin = 'https://b.test'.
    cl_abap_unit_assert=>assert_equals(
      act = header( 'Access-Control-Allow-Origin' )
      exp = '*' ).
  ENDMETHOD.

  METHOD answers_preflight.
    APPEND 'https://a.test' TO ms_settings-cors_origins.
    ms_request-method = 'OPTIONS'.
    ms_request-origin = 'https://a.test'.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 204 ).
    ms_request-origin = 'https://b.test'.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 0 ).
  ENDMETHOD.

  METHOD limits_the_rate.
    ms_settings-rate_limit = 1.
    ms_settings-rate_window_ms = 600000.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 0 ).
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 429 ).
    cl_abap_unit_assert=>assert_not_initial( act = header( 'Retry-After' ) ).
    ms_request-client = '127.0.0.2'.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 0 ).
  ENDMETHOD.

  METHOD never_limits_probes.
    ms_settings-rate_limit = 1.
    ms_settings-rate_window_ms = 600000.
    ms_request-path = '/ready'.
    DO 3 TIMES.
      cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 0 ).
    ENDDO.
  ENDMETHOD.

  METHOD requires_a_csrf_token.
    ms_settings-cookie_auth = abap_true.
    ms_settings-csrf_cookie = 'hithub_csrf'.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 0 ).
    ms_request-method = 'DELETE'.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 403 ).
    ms_request-csrf_token = 'token'.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 403 ).
    ms_request-cookie = 'hithub_csrf=other'.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 403 ).
    " Two empty values are equal and still prove nothing.
    ms_request-cookie = 'hithub_csrf='.
    CLEAR ms_request-csrf_token.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 403 ).
  ENDMETHOD.

  METHOD matches_the_csrf_cookie.
    ms_settings-cookie_auth = abap_true.
    ms_settings-csrf_cookie = 'hithub_csrf'.
    ms_request-method = 'POST'.
    ms_request-csrf_token = 'to+ken=='.
    ms_request-cookie = 'x_hithub_csrf=no; hithub_csrf=to+ken==; b=2'.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 0 ).
    ms_request-cookie = 'hithub_csrf=to%2Bken%3D%3D'.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 0 ).
    ms_request-cookie = 'x_hithub_csrf=to+ken=='.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 403 ).
  ENDMETHOD.

  METHOD rejects_large_bodies.
    ms_settings-body_limit = 10.
    ms_request-content_length = '10'.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 0 ).
    ms_request-content_length = '11'.
    cl_abap_unit_assert=>assert_equals( act = evaluate( )-status exp = 413 ).
  ENDMETHOD.

ENDCLASS.
