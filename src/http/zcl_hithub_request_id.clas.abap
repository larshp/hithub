CLASS zcl_hithub_request_id DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
    "! The identifier that correlates a response, its log lines and its audit
    "! events. A client may supply one, but it ends up in all three places, so
    "! anything but a short plain token is replaced.
    CLASS-METHODS resolve
      IMPORTING
        iv_supplied  TYPE string
      RETURNING
        VALUE(rv_id) TYPE string
      RAISING
        cx_uuid_error.
ENDCLASS.

CLASS zcl_hithub_request_id IMPLEMENTATION.

  METHOD resolve.
    FIND REGEX '^[A-Za-z0-9._-]{1,100}$' IN iv_supplied.
    IF sy-subrc = 0.
      rv_id = iv_supplied.
    ELSE.
      rv_id = cl_system_uuid=>if_system_uuid_static~create_uuid_c36( ).
    ENDIF.
  ENDMETHOD.

ENDCLASS.
