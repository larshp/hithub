CLASS ltcl_database_probe DEFINITION
  FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    METHODS reports_a_ready_database FOR TESTING RAISING cx_static_check.

ENDCLASS.

CLASS ltcl_database_probe IMPLEMENTATION.

  METHOD reports_a_ready_database.
    cl_abap_unit_assert=>assert_true(
      act = zcl_hithub_database_probe=>is_ready( ) ).
  ENDMETHOD.

ENDCLASS.
