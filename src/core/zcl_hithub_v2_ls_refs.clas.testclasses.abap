CLASS ltcl_test DEFINITION FOR TESTING DURATION SHORT RISK LEVEL HARMLESS FINAL.

  PRIVATE SECTION.
    METHODS lists_prefixed_refs FOR TESTING RAISING cx_static_check.
    METHODS includes_symref_target FOR TESTING RAISING cx_static_check.
    METHODS parses_arguments FOR TESTING RAISING cx_static_check.

ENDCLASS.

CLASS ltcl_test IMPLEMENTATION.

  METHOD lists_prefixed_refs.
    DATA lt_references TYPE zif_hithub_metadata_store=>ty_references.
    DATA ls_reference TYPE zif_hithub_metadata_store=>ty_reference.
    DATA lt_prefixes TYPE zcl_hithub_upload_request=>ty_lines.
    DATA lv_response TYPE xstring.
    DATA ls_packet TYPE zcl_hithub_pkt_line_codec=>ty_packet.
    DATA lv_rest TYPE xstring.

    ls_reference-repository_id = 'repo-v2'.
    ls_reference-algorithm = 'sha1'.
    ls_reference-name = 'refs/heads/main'.
    ls_reference-oid = '1111111111111111111111111111111111111111'.
    APPEND ls_reference TO lt_references.
    ls_reference-name = 'refs/tags/v1'.
    ls_reference-oid = '2222222222222222222222222222222222222222'.
    APPEND ls_reference TO lt_references.
    APPEND 'refs/heads/' TO lt_prefixes.
    lv_response = zcl_hithub_v2_ls_refs=>build(
      iv_repository_id = 'repo-v2'
      it_references    = lt_references
      it_ref_prefixes  = lt_prefixes ).
    ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_response ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_packet-payload
      exp = cl_abap_codepage=>convert_to(
        source = '1111111111111111111111111111111111111111 refs/heads/main' &&
        cl_abap_char_utilities=>newline ) ).
    lv_rest = lv_response+ls_packet-consumed_bytes.
    ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_rest ).
    cl_abap_unit_assert=>assert_equals( act = ls_packet-kind exp = 'flush' ).
  ENDMETHOD.

  METHOD parses_arguments.
    DATA(lv_newline) = cl_abap_char_utilities=>newline.
    DATA(ls_request) = zcl_hithub_v2_ls_refs=>parse(
      cl_abap_codepage=>convert_to(
        source = |0014command=ls-refs| && lv_newline && |0001| &&
          |0009peel| && lv_newline && |000csymrefs| && lv_newline &&
          |0019ref-prefix refs/tags/| && |0000| ) ).
    cl_abap_unit_assert=>assert_true( ls_request-peel ).
    cl_abap_unit_assert=>assert_true( ls_request-symrefs ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_request-ref_prefixes
      exp = VALUE zcl_hithub_upload_request=>ty_lines( ( |refs/tags/| ) ) ).

    " abapGit sends no arguments at all to list every reference.
    ls_request = zcl_hithub_v2_ls_refs=>parse(
      cl_abap_codepage=>convert_to(
        source = |0014command=ls-refs| && lv_newline && |0000| ) ).
    cl_abap_unit_assert=>assert_initial( ls_request ).
  ENDMETHOD.

  METHOD includes_symref_target.
    DATA lt_references TYPE zif_hithub_metadata_store=>ty_references.
    DATA ls_reference TYPE zif_hithub_metadata_store=>ty_reference.
    DATA lv_response TYPE xstring.
    DATA ls_packet TYPE zcl_hithub_pkt_line_codec=>ty_packet.

    ls_reference-repository_id = 'repo-v2'.
    ls_reference-algorithm = 'sha1'.
    ls_reference-name = 'HEAD'.
    ls_reference-oid = '1111111111111111111111111111111111111111'.
    ls_reference-symbolic_target = 'refs/heads/main'.
    APPEND ls_reference TO lt_references.
    lv_response = zcl_hithub_v2_ls_refs=>build(
      iv_repository_id = 'repo-v2'
      it_references = lt_references iv_symrefs = abap_true ).
    ls_packet = zcl_hithub_pkt_line_codec=>decode( lv_response ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_packet-payload
      exp = cl_abap_codepage=>convert_to(
        source = '1111111111111111111111111111111111111111 HEAD' &&
        ' symref-target:refs/heads/main' && cl_abap_char_utilities=>newline ) ).
  ENDMETHOD.

ENDCLASS.
