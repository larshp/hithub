CLASS zcl_hithub_rate_limiter DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
    "! Counts one request of a client against a fixed window and returns the
    "! seconds until the next window when the limit is used up, 0 when the
    "! request may proceed. The counters are held in class data, so they only
    "! work in a runtime where one process answers every request.
    CLASS-METHODS check
      IMPORTING
        iv_client             TYPE string
        iv_limit              TYPE i
        iv_window_ms          TYPE i
        iv_now_ms             TYPE int8 OPTIONAL
      RETURNING
        VALUE(rv_retry_after) TYPE i.

    CLASS-METHODS reset.

  PRIVATE SECTION.
    TYPES BEGIN OF ty_counter.
    TYPES   client   TYPE string.
    TYPES   requests TYPE i.
    TYPES   reset_at TYPE int8.
    TYPES END OF ty_counter.
    TYPES ty_counters TYPE HASHED TABLE OF ty_counter WITH UNIQUE KEY client.

    CLASS-DATA gt_counters TYPE ty_counters.

    CLASS-METHODS now_ms
      RETURNING
        VALUE(rv_now_ms) TYPE int8.
ENDCLASS.

CLASS zcl_hithub_rate_limiter IMPLEMENTATION.

  METHOD check.
    DATA ls_counter TYPE ty_counter.
    DATA lv_now_ms TYPE int8.
    FIELD-SYMBOLS <ls_counter> TYPE ty_counter.

    rv_retry_after = 0.
    IF iv_limit <= 0.
      RETURN.
    ENDIF.
    lv_now_ms = iv_now_ms.
    IF lv_now_ms IS INITIAL.
      lv_now_ms = now_ms( ).
    ENDIF.

    DELETE gt_counters WHERE reset_at <= lv_now_ms.
    " Has no effect when the client already has a counter in this window.
    ls_counter-client = iv_client.
    ls_counter-reset_at = lv_now_ms + iv_window_ms.
    INSERT ls_counter INTO TABLE gt_counters.

    READ TABLE gt_counters ASSIGNING <ls_counter>
      WITH TABLE KEY client = iv_client.
    IF sy-subrc <> 0.
      RETURN.
    ENDIF.
    IF <ls_counter>-requests >= iv_limit.
      rv_retry_after = ( <ls_counter>-reset_at - lv_now_ms + 999 ) DIV 1000.
      RETURN.
    ENDIF.
    <ls_counter>-requests = <ls_counter>-requests + 1.
  ENDMETHOD.

  METHOD reset.
    CLEAR gt_counters.
  ENDMETHOD.

  METHOD now_ms.
    CONSTANTS lc_epoch TYPE timestampl VALUE '19700101000000.0000000'.
    DATA lv_now TYPE timestampl.
    DATA lv_seconds TYPE decfloat34.

    GET TIME STAMP FIELD lv_now.
    lv_seconds = cl_abap_tstmp=>subtract(
      tstmp1 = lv_now
      tstmp2 = lc_epoch ).
    rv_now_ms = floor( lv_seconds * 1000 ).
  ENDMETHOD.

ENDCLASS.
