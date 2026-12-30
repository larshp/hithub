CLASS zcl_hithub_database_probe DEFINITION
  PUBLIC
  FINAL
  CREATE PRIVATE.

  PUBLIC SECTION.
    "! Whether the database answers and has the HitHub tables. An empty
    "! repository table is a ready system.
    CLASS-METHODS is_ready
      RETURNING
        VALUE(rv_ready) TYPE abap_bool.
ENDCLASS.

CLASS zcl_hithub_database_probe IMPLEMENTATION.

  METHOD is_ready.
    DATA lv_id TYPE zhi_repository-id.

    TRY.
        SELECT SINGLE id FROM zhi_repository INTO @lv_id
          WHERE id = @lv_id.
        rv_ready = abap_true.
      CATCH cx_sy_open_sql_db cx_sy_dynamic_osql_error.
        rv_ready = abap_false.
    ENDTRY.
  ENDMETHOD.

ENDCLASS.
