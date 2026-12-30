CLASS zcl_hithub_http_guard DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
    TYPES BEGIN OF ty_request.
    TYPES   method         TYPE string.
    TYPES   path           TYPE string.
    TYPES   client         TYPE string.
    TYPES   origin         TYPE string.
    TYPES   cookie         TYPE string.
    TYPES   csrf_token     TYPE string.
    TYPES   content_length TYPE string.
    TYPES END OF ty_request.

    "! A status of 0 admits the request. The headers belong on the response
    "! either way.
    TYPES BEGIN OF ty_decision.
    TYPES   status  TYPE i.
    TYPES   title   TYPE string.
    TYPES   type    TYPE string.
    TYPES   detail  TYPE string.
    TYPES   headers TYPE tihttpnvp.
    TYPES END OF ty_decision.

    "! Applies the request policies before the request is routed. Returns
    "! false when the guard has already written the response.
    CLASS-METHODS admit
      IMPORTING
        server             TYPE REF TO if_http_server
      RETURNING
        VALUE(rv_admitted) TYPE abap_bool
      RAISING
        cx_static_check.

    CLASS-METHODS evaluate
      IMPORTING
        is_request         TYPE ty_request
        is_settings        TYPE zcl_hithub_http_settings=>ty_settings
      RETURNING
        VALUE(rs_decision) TYPE ty_decision.

  PRIVATE SECTION.
    "! The hash is the inline script of index.html, which has to run before
    "! the browser can know where the service is mounted. The security smoke
    "! test compares the two.
    CONSTANTS c_script_hash TYPE string
      VALUE 'sha256-dtpq6E07C3S125MU43w9nF1acKqdkddRFf2mvnUbC5A='.

    CLASS-METHODS content_security_policy
      RETURNING
        VALUE(rv_policy) TYPE string.

    CLASS-METHODS allowed_origin
      IMPORTING
        iv_origin         TYPE string
        it_origins        TYPE zcl_hithub_http_settings=>ty_origins
      RETURNING
        VALUE(rv_allowed) TYPE string.

    CLASS-METHODS has_valid_csrf_token
      IMPORTING
        is_request      TYPE ty_request
        iv_cookie_name  TYPE string
      RETURNING
        VALUE(rv_valid) TYPE abap_bool.

    CLASS-METHODS is_too_large
      IMPORTING
        iv_content_length   TYPE string
        iv_limit            TYPE int8
      RETURNING
        VALUE(rv_too_large) TYPE abap_bool.
ENDCLASS.

CLASS zcl_hithub_http_guard IMPLEMENTATION.

  METHOD admit.
    DATA ls_request TYPE ty_request.
    DATA ls_header TYPE ihttpnvp.
    DATA lv_request_id TYPE string.

    " The routes read the identifier back from the request, so an audit event
    " carries the same one the client is told about.
    lv_request_id = zcl_hithub_request_id=>resolve(
      server->request->get_header_field( 'X-Request-ID' ) ).
    server->request->set_header_field(
      name  = 'X-Request-ID'
      value = lv_request_id ).
    server->response->set_header_field(
      name  = 'X-Request-ID'
      value = lv_request_id ).
    server->response->set_header_field(
      name  = 'Content-Security-Policy'
      value = content_security_policy( ) ).

    ls_request-method = server->request->get_method( ).
    ls_request-path = server->request->get_header_field( '~path_info' ).
    ls_request-client = server->request->get_header_field( '~remote_addr' ).
    ls_request-origin = server->request->get_header_field( 'Origin' ).
    ls_request-cookie = server->request->get_header_field( 'Cookie' ).
    ls_request-csrf_token = server->request->get_header_field( 'X-CSRF-Token' ).
    ls_request-content_length = server->request->get_header_field(
      'Content-Length' ).

    DATA(ls_decision) = evaluate(
      is_request  = ls_request
      is_settings = zcl_hithub_http_settings=>get( ) ).
    LOOP AT ls_decision-headers INTO ls_header.
      server->response->set_header_field(
        name  = ls_header-name
        value = ls_header-value ).
    ENDLOOP.
    IF ls_decision-status = 0.
      rv_admitted = abap_true.
      RETURN.
    ENDIF.

    server->response->set_status(
      code   = ls_decision-status
      reason = ls_decision-title ).
    IF ls_decision-type IS NOT INITIAL.
      DATA(ls_problem) = zcl_hithub_problem_response=>build(
        iv_status   = ls_decision-status
        iv_type     = ls_decision-type
        iv_title    = ls_decision-title
        iv_detail   = ls_decision-detail
        iv_instance = server->request->get_header_field( '~script_name' )
          && ls_request-path ).
      server->response->set_content_type( ls_problem-content_type ).
      server->response->set_data( ls_problem-body ).
    ENDIF.
  ENDMETHOD.

  METHOD evaluate.
    DATA ls_header TYPE ihttpnvp.
    DATA lv_origin TYPE string.
    DATA lv_client TYPE string.
    DATA lv_retry_after TYPE i.

    " A probe has to answer while a client is being throttled.
    IF is_request-path = '/live' OR is_request-path = '/ready'.
      RETURN.
    ENDIF.

    lv_origin = allowed_origin(
      iv_origin  = is_request-origin
      it_origins = is_settings-cors_origins ).
    IF lv_origin IS NOT INITIAL.
      ls_header-name = 'Access-Control-Allow-Origin'.
      ls_header-value = lv_origin.
      APPEND ls_header TO rs_decision-headers.
      ls_header-name = 'Vary'.
      ls_header-value = 'Origin'.
      APPEND ls_header TO rs_decision-headers.
      ls_header-name = 'Access-Control-Allow-Methods'.
      ls_header-value = 'GET,POST,PATCH,PUT,DELETE,OPTIONS'.
      APPEND ls_header TO rs_decision-headers.
      ls_header-name = 'Access-Control-Allow-Headers'.
      ls_header-value = 'Content-Type,If-Match,Idempotency-Key,X-Request-ID'.
      APPEND ls_header TO rs_decision-headers.
      IF is_request-method = 'OPTIONS'.
        rs_decision-status = 204.
        rs_decision-title = 'No Content'.
        RETURN.
      ENDIF.
    ENDIF.

    lv_client = is_request-client.
    IF lv_client IS INITIAL.
      lv_client = 'unknown'.
    ENDIF.
    lv_retry_after = zcl_hithub_rate_limiter=>check(
      iv_client    = lv_client
      iv_limit     = is_settings-rate_limit
      iv_window_ms = is_settings-rate_window_ms ).
    IF lv_retry_after > 0.
      ls_header-name = 'Retry-After'.
      ls_header-value = |{ lv_retry_after }|.
      APPEND ls_header TO rs_decision-headers.
      rs_decision-status = 429.
      rs_decision-title = 'Too Many Requests'.
      rs_decision-type = 'https://hithub.invalid/problems/rate-limit'.
      rs_decision-detail = 'The request rate limit has been exceeded.'.
      RETURN.
    ENDIF.

    IF is_settings-cookie_auth = abap_true
        AND ( is_request-method = 'POST' OR is_request-method = 'PATCH'
          OR is_request-method = 'PUT' OR is_request-method = 'DELETE' )
        AND has_valid_csrf_token(
          is_request     = is_request
          iv_cookie_name = is_settings-csrf_cookie ) = abap_false.
      rs_decision-status = 403.
      rs_decision-title = 'Forbidden'.
      rs_decision-type = 'https://hithub.invalid/problems/csrf'.
      rs_decision-detail =
        'A valid CSRF token is required for cookie-authenticated mutations.'.
      RETURN.
    ENDIF.

    IF is_too_large(
        iv_content_length = is_request-content_length
        iv_limit          = is_settings-body_limit ) = abap_true.
      rs_decision-status = 413.
      rs_decision-title = 'Payload Too Large'.
      rs_decision-type = 'https://hithub.invalid/problems/request-too-large'.
      rs_decision-detail =
        'The request body exceeds the configured request limit.'.
    ENDIF.
  ENDMETHOD.

  METHOD content_security_policy.
    rv_policy = `default-src 'self'; `
      && `base-uri 'self'; `
      && `connect-src 'self'; `
      && `font-src 'self'; `
      && `form-action 'self'; `
      && `frame-ancestors 'none'; `
      && `img-src 'self' data:; `
      && `object-src 'none'; `
      && |script-src 'self' '{ c_script_hash }'; |
      && `style-src 'self'`.
  ENDMETHOD.

  METHOD allowed_origin.
    READ TABLE it_origins WITH KEY table_line = '*' TRANSPORTING NO FIELDS.
    IF sy-subrc = 0.
      rv_allowed = '*'.
      RETURN.
    ENDIF.
    IF iv_origin IS INITIAL.
      RETURN.
    ENDIF.
    READ TABLE it_origins WITH KEY table_line = iv_origin
      TRANSPORTING NO FIELDS.
    IF sy-subrc = 0.
      rv_allowed = iv_origin.
    ENDIF.
  ENDMETHOD.

  METHOD has_valid_csrf_token.
    DATA lt_cookies TYPE STANDARD TABLE OF string WITH EMPTY KEY.
    DATA lv_cookie TYPE string.
    DATA lv_name TYPE string.
    DATA lv_value TYPE string.

    rv_valid = abap_false.
    IF is_request-csrf_token IS INITIAL.
      RETURN.
    ENDIF.
    SPLIT is_request-cookie AT ';' INTO TABLE lt_cookies.
    LOOP AT lt_cookies INTO lv_cookie.
      " Only the first equal sign separates, a base64 token ends in more.
      FIND REGEX '^\s*([^=]*)=(.*)$' IN lv_cookie
        SUBMATCHES lv_name lv_value.
      IF sy-subrc <> 0 OR lv_name <> iv_cookie_name.
        CONTINUE.
      ENDIF.
      IF lv_value = is_request-csrf_token
          OR cl_http_utility=>unescape_url( lv_value )
            = is_request-csrf_token.
        rv_valid = abap_true.
      ENDIF.
      RETURN.
    ENDLOOP.
  ENDMETHOD.

  METHOD is_too_large.
    DATA lv_length TYPE int8.

    rv_too_large = abap_false.
    IF iv_limit <= 0.
      RETURN.
    ENDIF.
    FIND REGEX '^[0-9]{1,18}$' IN iv_content_length.
    IF sy-subrc <> 0.
      RETURN.
    ENDIF.
    lv_length = iv_content_length.
    IF lv_length > iv_limit.
      rv_too_large = abap_true.
    ENDIF.
  ENDMETHOD.

ENDCLASS.
