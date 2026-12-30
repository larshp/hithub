CLASS zcl_hithub_http_settings DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
    TYPES ty_origins TYPE STANDARD TABLE OF string WITH EMPTY KEY.

    TYPES BEGIN OF ty_settings.
    TYPES   cors_origins   TYPE ty_origins.
    TYPES   cookie_auth    TYPE abap_bool.
    TYPES   csrf_cookie    TYPE string.
    TYPES   body_limit     TYPE int8.
    TYPES   rate_limit     TYPE i.
    TYPES   rate_window_ms TYPE i.
    TYPES END OF ty_settings.

    "! Turns the request policies on for a host that has nothing in front of
    "! it. The values are the unparsed settings, an empty or malformed one
    "! falls back to its default. An installed SAP service never calls this:
    "! there ICF, Web Dispatcher or the gateway enforce these limits, so
    "! without a call every policy stays off.
    CLASS-METHODS configure
      IMPORTING
        iv_cors_origins   TYPE string OPTIONAL
        iv_cookie_auth    TYPE string OPTIONAL
        iv_csrf_cookie    TYPE string OPTIONAL
        iv_body_limit     TYPE string OPTIONAL
        iv_rate_limit     TYPE string OPTIONAL
        iv_rate_window_ms TYPE string OPTIONAL.

    CLASS-METHODS get
      RETURNING
        VALUE(rs_settings) TYPE ty_settings.

    "! The limit in bytes, 0 when there is none. The host needs the number to
    "! stop reading a body before it is all in memory.
    CLASS-METHODS body_limit
      RETURNING
        VALUE(rv_bytes) TYPE int8.

    CLASS-METHODS reset.

  PRIVATE SECTION.
    CONSTANTS c_default_csrf_cookie TYPE string VALUE 'hithub_csrf'.
    CONSTANTS c_default_body_limit TYPE string VALUE '64mb'.
    CONSTANTS c_default_rate_limit TYPE i VALUE 300.
    CONSTANTS c_default_rate_window_ms TYPE i VALUE 60000.

    CLASS-DATA gs_settings TYPE ty_settings.

    CLASS-METHODS parse_origins
      IMPORTING
        iv_value          TYPE string
      RETURNING
        VALUE(rt_origins) TYPE ty_origins.

    "! Reads sizes such as 512, 512b, 100kb, 1.5mb and 1gb. Returns -1 when
    "! the value is not a size.
    CLASS-METHODS parse_size
      IMPORTING
        iv_value        TYPE string
      RETURNING
        VALUE(rv_bytes) TYPE int8.

    "! Negative numbers mean disabled, just as 0 does.
    CLASS-METHODS parse_number
      IMPORTING
        iv_value         TYPE string
        iv_default       TYPE i
      RETURNING
        VALUE(rv_number) TYPE i.
ENDCLASS.

CLASS zcl_hithub_http_settings IMPLEMENTATION.

  METHOD configure.
    reset( ).
    gs_settings-cors_origins = parse_origins( iv_cors_origins ).
    IF iv_cookie_auth = 'true'.
      gs_settings-cookie_auth = abap_true.
    ENDIF.
    gs_settings-csrf_cookie = iv_csrf_cookie.
    IF gs_settings-csrf_cookie IS INITIAL.
      gs_settings-csrf_cookie = c_default_csrf_cookie.
    ENDIF.
    gs_settings-body_limit = parse_size( iv_body_limit ).
    IF gs_settings-body_limit < 0.
      gs_settings-body_limit = parse_size( c_default_body_limit ).
    ENDIF.
    gs_settings-rate_limit = parse_number(
      iv_value   = iv_rate_limit
      iv_default = c_default_rate_limit ).
    gs_settings-rate_window_ms = parse_number(
      iv_value   = iv_rate_window_ms
      iv_default = c_default_rate_window_ms ).
  ENDMETHOD.

  METHOD get.
    rs_settings = gs_settings.
  ENDMETHOD.

  METHOD body_limit.
    rv_bytes = gs_settings-body_limit.
  ENDMETHOD.

  METHOD reset.
    CLEAR gs_settings.
  ENDMETHOD.

  METHOD parse_origins.
    DATA lt_parts TYPE ty_origins.
    DATA lv_part TYPE string.

    SPLIT iv_value AT ',' INTO TABLE lt_parts.
    LOOP AT lt_parts INTO lv_part.
      CONDENSE lv_part.
      IF lv_part IS NOT INITIAL.
        APPEND lv_part TO rt_origins.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD parse_size.
    DATA lv_number TYPE string.
    DATA lv_fraction TYPE string.
    DATA lv_unit TYPE string.
    DATA lv_size TYPE decfloat34.
    DATA lv_factor TYPE int8.

    FIND REGEX '^([0-9]{1,9})(\.[0-9]{1,6})?[ ]*([kmg]?b)?$'
      IN iv_value IGNORING CASE
      SUBMATCHES lv_number lv_fraction lv_unit.
    IF sy-subrc <> 0.
      rv_bytes = -1.
      RETURN.
    ENDIF.
    TRANSLATE lv_unit TO LOWER CASE.
    CASE lv_unit.
      WHEN 'kb'.
        lv_factor = 1024.
      WHEN 'mb'.
        lv_factor = 1048576.
      WHEN 'gb'.
        lv_factor = 1073741824.
      WHEN OTHERS.
        lv_factor = 1.
    ENDCASE.
    lv_size = lv_number && lv_fraction.
    rv_bytes = floor( lv_size * lv_factor ).
  ENDMETHOD.

  METHOD parse_number.
    FIND REGEX '^-[0-9]+$' IN iv_value.
    IF sy-subrc = 0.
      rv_number = 0.
      RETURN.
    ENDIF.
    FIND REGEX '^[0-9]{1,9}$' IN iv_value.
    IF sy-subrc = 0.
      rv_number = iv_value.
    ELSE.
      rv_number = iv_default.
    ENDIF.
  ENDMETHOD.

ENDCLASS.
