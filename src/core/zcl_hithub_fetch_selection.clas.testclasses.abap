CLASS ltcl_selection DEFINITION
  FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    CONSTANTS c_repository TYPE string VALUE 'fetch-selection-repository'.

    DATA mo_store TYPE REF TO zif_hithub_object_store.
    DATA mv_blob TYPE string.
    DATA mv_tree TYPE string.
    DATA mv_first TYPE string.
    DATA mv_second TYPE string.
    DATA mv_third TYPE string.
    DATA mv_tag TYPE string.

    "! Three commits at the times 100, 200 and 300 with the same tree, and an
    "! annotated tag on the first.
    METHODS setup RAISING cx_static_check.
    METHODS returns_everything FOR TESTING RAISING cx_static_check.
    METHODS limits_the_depth FOR TESTING RAISING cx_static_check.
    METHODS reports_no_shallow_root FOR TESTING RAISING cx_static_check.
    METHODS leaves_out_older_commits FOR TESTING RAISING cx_static_check.
    METHODS keeps_an_old_wanted_commit FOR TESTING RAISING cx_static_check.
    METHODS leaves_out_a_reference FOR TESTING RAISING cx_static_check.
    METHODS rejects_unknown_reference FOR TESTING RAISING cx_static_check.
    METHODS stops_at_client_shallows FOR TESTING RAISING cx_static_check.
    METHODS deepens_relatively FOR TESTING RAISING cx_static_check.
    METHODS unshallows FOR TESTING RAISING cx_static_check.
    METHODS leaves_out_blobs FOR TESTING RAISING cx_static_check.
    METHODS returns_every_tree FOR TESTING RAISING cx_static_check.
    METHODS follows_wanted_tags FOR TESTING RAISING cx_static_check.
    METHODS counts_the_shortest_path FOR TESTING RAISING cx_static_check.

    METHODS put
      IMPORTING
        iv_type       TYPE string
        iv_payload    TYPE xstring
      RETURNING
        VALUE(rv_oid) TYPE string
      RAISING
        cx_static_check.

    METHODS commit
      IMPORTING
        iv_time       TYPE i
        it_parents    TYPE zcl_hithub_commit_codec=>ty_parents OPTIONAL
      RETURNING
        VALUE(rv_oid) TYPE string
      RAISING
        cx_static_check.

    METHODS select
      IMPORTING
        is_request       TYPE zcl_hithub_v2_fetch=>ty_request
      RETURNING
        VALUE(rs_result) TYPE zcl_hithub_fetch_selection=>ty_result
      RAISING
        cx_static_check.

    METHODS assert_objects
      IMPORTING
        is_result TYPE zcl_hithub_fetch_selection=>ty_result
        it_oids   TYPE zcl_hithub_v2_fetch=>ty_lines.
ENDCLASS.

CLASS ltcl_selection IMPLEMENTATION.

  METHOD setup.
    DATA lt_entries TYPE zcl_hithub_tree_codec=>ty_entries.
    DATA ls_tag TYPE zcl_hithub_tag_codec=>ty_tag.

    mo_store = NEW zcl_hithub_local_object_store( ).
    mv_blob = put( iv_type    = 'blob'
                   iv_payload = cl_abap_codepage=>convert_to( source = 'text' ) ).
    APPEND VALUE #( mode = '100644' name = 'file.txt'
      oid = zcl_hithub_object_id=>to_bytes( mv_blob ) ) TO lt_entries.
    mv_tree = put( iv_type    = 'tree'
                   iv_payload = zcl_hithub_tree_codec=>encode( lt_entries ) ).
    mv_first = commit( 100 ).
    mv_second = commit( iv_time = 200 it_parents = VALUE #( ( mv_first ) ) ).
    mv_third = commit( iv_time = 300 it_parents = VALUE #( ( mv_second ) ) ).
    ls_tag-object = mv_first.
    ls_tag-type = 'commit'.
    ls_tag-tag = 'v1'.
    ls_tag-tagger = 'Alice <alice@example.com> 100 +0000'.
    ls_tag-message = 'first'.
    mv_tag = put( iv_type    = 'tag'
                  iv_payload = zcl_hithub_tag_codec=>encode( ls_tag ) ).
  ENDMETHOD.

  METHOD put.
    DATA ls_object TYPE zif_hithub_object_store=>ty_object.

    rv_oid = zcl_hithub_object_id=>calculate(
      iv_type = iv_type iv_payload = iv_payload ).
    ls_object-key-repository_id = c_repository.
    ls_object-key-algorithm = 'sha1'.
    ls_object-key-oid = rv_oid.
    ls_object-type = iv_type.
    ls_object-size = xstrlen( iv_payload ).
    ls_object-payload = iv_payload.
    mo_store->write( ls_object ).
  ENDMETHOD.

  METHOD commit.
    DATA ls_commit TYPE zcl_hithub_commit_codec=>ty_commit.

    ls_commit-tree = mv_tree.
    ls_commit-parents = it_parents.
    ls_commit-author = 'Alice <alice@example.com> 1 +0000'.
    ls_commit-committer = |Alice <alice@example.com> { iv_time } +0000|.
    ls_commit-message = 'commit'.
    rv_oid = put( iv_type    = 'commit'
                  iv_payload = zcl_hithub_commit_codec=>encode( ls_commit ) ).
  ENDMETHOD.

  METHOD select.
    DATA lt_references TYPE zif_hithub_metadata_store=>ty_references.

    APPEND VALUE #( name = 'refs/tags/v1' oid = mv_tag ) TO lt_references.
    DATA(lo_selection) = NEW zcl_hithub_fetch_selection(
      io_reader        = NEW zcl_hithub_object_reader( mo_store )
      iv_repository_id = c_repository ).
    rs_result = lo_selection->select(
      is_request    = is_request
      it_references = lt_references ).
  ENDMETHOD.

  METHOD assert_objects.
    DATA lt_actual TYPE zcl_hithub_v2_fetch=>ty_lines.
    DATA lt_expected TYPE zcl_hithub_v2_fetch=>ty_lines.
    DATA ls_object TYPE zif_hithub_object_store=>ty_object.

    LOOP AT is_result-objects INTO ls_object.
      APPEND ls_object-key-oid TO lt_actual.
    ENDLOOP.
    lt_expected = it_oids.
    SORT lt_actual BY table_line.
    SORT lt_expected BY table_line.
    cl_abap_unit_assert=>assert_equals( act = lt_actual exp = lt_expected ).
  ENDMETHOD.

  METHOD returns_everything.
    DATA(ls_result) = select( VALUE #( wants = VALUE #( ( mv_third ) ) ) ).
    cl_abap_unit_assert=>assert_true( ls_result-valid ).
    assert_objects(
      is_result = ls_result
      it_oids   = VALUE #( ( mv_first ) ( mv_second ) ( mv_third ) ( mv_tree ) ( mv_blob ) ) ).
    cl_abap_unit_assert=>assert_initial( ls_result-shallows ).
  ENDMETHOD.

  METHOD limits_the_depth.
    DATA(ls_result) = select( VALUE #(
      wants = VALUE #( ( mv_third ) ) deepen = abap_true depth = 2 ) ).
    assert_objects(
      is_result = ls_result
      it_oids   = VALUE #( ( mv_second ) ( mv_third ) ( mv_tree ) ( mv_blob ) ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-shallows
      exp = VALUE zcl_hithub_v2_fetch=>ty_lines( ( mv_second ) ) ).
  ENDMETHOD.

  METHOD reports_no_shallow_root.
    DATA(ls_result) = select( VALUE #(
      wants = VALUE #( ( mv_third ) ) deepen = abap_true depth = 3 ) ).
    assert_objects(
      is_result = ls_result
      it_oids   = VALUE #( ( mv_first ) ( mv_second ) ( mv_third ) ( mv_tree ) ( mv_blob ) ) ).
    cl_abap_unit_assert=>assert_initial( ls_result-shallows ).
  ENDMETHOD.

  METHOD leaves_out_older_commits.
    DATA(ls_result) = select( VALUE #(
      wants = VALUE #( ( mv_third ) ) deepen = abap_true deepen_since = 200 ) ).
    assert_objects(
      is_result = ls_result
      it_oids   = VALUE #( ( mv_second ) ( mv_third ) ( mv_tree ) ( mv_blob ) ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-shallows
      exp = VALUE zcl_hithub_v2_fetch=>ty_lines( ( mv_second ) ) ).
  ENDMETHOD.

  METHOD keeps_an_old_wanted_commit.
    " Without the wanted commit itself the client could not finish the fetch.
    " Its parent is left out, although it carries a later date.
    DATA(lv_parent) = commit( 400 ).
    DATA(lv_wanted) = commit( iv_time = 200 it_parents = VALUE #( ( lv_parent ) ) ).
    DATA(ls_result) = select( VALUE #(
      wants = VALUE #( ( lv_wanted ) ) deepen = abap_true deepen_since = 300 ) ).
    assert_objects(
      is_result = ls_result
      it_oids   = VALUE #( ( lv_wanted ) ( mv_tree ) ( mv_blob ) ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-shallows
      exp = VALUE zcl_hithub_v2_fetch=>ty_lines( ( lv_wanted ) ) ).
  ENDMETHOD.

  METHOD leaves_out_a_reference.
    DATA(ls_result) = select( VALUE #(
      wants = VALUE #( ( mv_third ) ) deepen = abap_true
      deepen_not = VALUE #( ( |v1| ) ) ) ).
    assert_objects(
      is_result = ls_result
      it_oids   = VALUE #( ( mv_second ) ( mv_third ) ( mv_tree ) ( mv_blob ) ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-shallows
      exp = VALUE zcl_hithub_v2_fetch=>ty_lines( ( mv_second ) ) ).
  ENDMETHOD.

  METHOD rejects_unknown_reference.
    DATA(ls_result) = select( VALUE #(
      wants = VALUE #( ( mv_third ) ) deepen = abap_true
      deepen_not = VALUE #( ( |missing| ) ) ) ).
    cl_abap_unit_assert=>assert_false( ls_result-valid ).
  ENDMETHOD.

  METHOD stops_at_client_shallows.
    DATA(ls_result) = select( VALUE #(
      wants = VALUE #( ( mv_third ) ) shallows = VALUE #( ( mv_second ) ) ) ).
    assert_objects(
      is_result = ls_result
      it_oids   = VALUE #( ( mv_second ) ( mv_third ) ( mv_tree ) ( mv_blob ) ) ).
    cl_abap_unit_assert=>assert_initial( ls_result-shallows ).
    cl_abap_unit_assert=>assert_initial( ls_result-unshallows ).
  ENDMETHOD.

  METHOD deepens_relatively.
    DATA(lv_fourth) = commit( iv_time = 400 it_parents = VALUE #( ( mv_third ) ) ).
    DATA(ls_result) = select( VALUE #(
      wants = VALUE #( ( lv_fourth ) ) shallows = VALUE #( ( mv_third ) )
      deepen = abap_true deepen_relative = abap_true depth = 1 ) ).
    assert_objects(
      is_result = ls_result
      it_oids   = VALUE #( ( mv_second ) ( mv_third ) ( lv_fourth ) ( mv_tree ) ( mv_blob ) ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-shallows
      exp = VALUE zcl_hithub_v2_fetch=>ty_lines( ( mv_second ) ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-unshallows
      exp = VALUE zcl_hithub_v2_fetch=>ty_lines( ( mv_third ) ) ).
  ENDMETHOD.

  METHOD unshallows.
    DATA(ls_result) = select( VALUE #(
      wants = VALUE #( ( mv_third ) ) shallows = VALUE #( ( mv_third ) )
      deepen = abap_true depth = 2147483647 ) ).
    cl_abap_unit_assert=>assert_equals( act = lines( ls_result-objects ) exp = 5 ).
    cl_abap_unit_assert=>assert_initial( ls_result-shallows ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-unshallows
      exp = VALUE zcl_hithub_v2_fetch=>ty_lines( ( mv_third ) ) ).
  ENDMETHOD.

  METHOD leaves_out_blobs.
    DATA(ls_result) = select( VALUE #(
      wants = VALUE #( ( mv_first ) ) omit_blobs = abap_true ) ).
    assert_objects(
      is_result = ls_result
      it_oids   = VALUE #( ( mv_first ) ( mv_tree ) ) ).
    ls_result = select( VALUE #(
      wants = VALUE #( ( mv_blob ) ) omit_blobs = abap_true ) ).
    assert_objects( is_result = ls_result it_oids = VALUE #( ( mv_blob ) ) ).
  ENDMETHOD.

  METHOD returns_every_tree.
    DATA lt_entries TYPE zcl_hithub_tree_codec=>ty_entries.

    DATA(lv_folder) = mv_tree.
    APPEND VALUE #( mode = '040000' name = 'src'
      oid = zcl_hithub_object_id=>to_bytes( lv_folder ) ) TO lt_entries.
    mv_tree = put( iv_type    = 'tree'
                   iv_payload = zcl_hithub_tree_codec=>encode( lt_entries ) ).
    DATA(lv_nested) = mv_tree.
    DATA(lv_fourth) = commit( iv_time = 400 it_parents = VALUE #( ( mv_third ) ) ).
    CLEAR lt_entries.
    APPEND VALUE #( mode = '100644' name = 'other.txt'
      oid = zcl_hithub_object_id=>to_bytes( mv_blob ) ) TO lt_entries.
    mv_tree = put( iv_type    = 'tree'
                   iv_payload = zcl_hithub_tree_codec=>encode( lt_entries ) ).
    DATA(lv_fifth) = commit( iv_time = 500 it_parents = VALUE #( ( lv_fourth ) ) ).

    assert_objects(
      is_result = select( VALUE #(
        wants = VALUE #( ( lv_fifth ) ) deepen = abap_true
        deepen_since = 400 omit_blobs = abap_true ) )
      it_oids   = VALUE #( ( lv_fifth ) ( mv_tree )
        ( lv_fourth ) ( lv_nested ) ( lv_folder ) ) ).
  ENDMETHOD.

  METHOD follows_wanted_tags.
    DATA(ls_result) = select( VALUE #(
      wants = VALUE #( ( mv_tag ) ) deepen = abap_true depth = 1 ) ).
    assert_objects(
      is_result = ls_result
      it_oids   = VALUE #( ( mv_tag ) ( mv_first ) ( mv_tree ) ( mv_blob ) ) ).
  ENDMETHOD.

  METHOD counts_the_shortest_path.
    " The first commit is a direct parent of the merge as well.
    DATA(lv_merge) = commit(
      iv_time    = 400
      it_parents = VALUE #( ( mv_third ) ( mv_first ) ) ).
    DATA(ls_result) = select( VALUE #(
      wants = VALUE #( ( lv_merge ) ) deepen = abap_true depth = 2 ) ).
    assert_objects(
      is_result = ls_result
      it_oids   = VALUE #( ( lv_merge ) ( mv_third ) ( mv_first ) ( mv_tree ) ( mv_blob ) ) ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-shallows
      exp = VALUE zcl_hithub_v2_fetch=>ty_lines( ( mv_third ) ) ).
  ENDMETHOD.

ENDCLASS.
