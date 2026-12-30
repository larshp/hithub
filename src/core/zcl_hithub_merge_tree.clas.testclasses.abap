CLASS ltcl_merge_tree DEFINITION
  FINAL FOR TESTING
  DURATION SHORT
  RISK LEVEL HARMLESS.

  PRIVATE SECTION.
    TYPES:
      BEGIN OF ty_file,
        path TYPE string,
        text TYPE string,
      END OF ty_file,
      ty_files   TYPE STANDARD TABLE OF ty_file WITH EMPTY KEY,
      ty_strings TYPE STANDARD TABLE OF string WITH EMPTY KEY.

    CONSTANTS c_repository TYPE string VALUE 'merge-tree-repository'.

    DATA mo_store TYPE REF TO zif_hithub_object_store.

    METHODS setup.
    METHODS keeps_changes_of_both_sides FOR TESTING RAISING cx_static_check.
    METHODS applies_deletions FOR TESTING RAISING cx_static_check.
    METHODS reports_edit_conflicts FOR TESTING RAISING cx_static_check.
    METHODS reports_delete_conflict FOR TESTING RAISING cx_static_check.
    METHODS uses_the_latest_merge_base FOR TESTING RAISING cx_static_check.
    METHODS rejects_ambiguous_base FOR TESTING RAISING cx_static_check.
    METHODS rejects_unrelated_history FOR TESTING RAISING cx_static_check.

    METHODS put
      IMPORTING
        iv_type       TYPE string
        iv_payload    TYPE xstring
      RETURNING
        VALUE(rv_oid) TYPE string
      RAISING
        cx_static_check.

    "! Files are either at the root or one directory deep.
    METHODS tree
      IMPORTING
        it_files      TYPE ty_files
      RETURNING
        VALUE(rv_oid) TYPE string
      RAISING
        cx_static_check.

    METHODS commit
      IMPORTING
        it_files      TYPE ty_files
        it_parents    TYPE ty_strings OPTIONAL
      RETURNING
        VALUE(rv_oid) TYPE string
      RAISING
        cx_static_check.

    METHODS merge
      IMPORTING
        iv_target        TYPE string
        iv_source        TYPE string
      RETURNING
        VALUE(rs_result) TYPE zcl_hithub_merge_tree=>ty_result
      RAISING
        cx_static_check.
ENDCLASS.

CLASS ltcl_merge_tree IMPLEMENTATION.

  METHOD setup.
    mo_store = NEW zcl_hithub_local_object_store( ).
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
    IF mo_store->contains( ls_object-key ) = abap_false.
      mo_store->write( ls_object ).
    ENDIF.
  ENDMETHOD.

  METHOD tree.
    DATA lt_entries TYPE zcl_hithub_tree_codec=>ty_entries.
    DATA ls_entry TYPE zcl_hithub_tree_codec=>ty_entry.
    DATA lt_nested TYPE ty_files.
    DATA ls_nested TYPE ty_file.
    DATA ls_file TYPE ty_file.
    DATA ls_other TYPE ty_file.
    DATA lv_directory TYPE string.
    DATA lv_name TYPE string.

    LOOP AT it_files INTO ls_file.
      CLEAR ls_entry.
      IF ls_file-path CS '/'.
        SPLIT ls_file-path AT '/' INTO lv_directory lv_name.
        READ TABLE lt_entries WITH KEY name = lv_directory
          TRANSPORTING NO FIELDS.
        IF sy-subrc = 0.
          CONTINUE.
        ENDIF.
        CLEAR lt_nested.
        LOOP AT it_files INTO ls_other.
          IF ls_other-path CP |{ lv_directory }/*|.
            SPLIT ls_other-path AT '/' INTO lv_name ls_nested-path.
            ls_nested-text = ls_other-text.
            APPEND ls_nested TO lt_nested.
          ENDIF.
        ENDLOOP.
        ls_entry-mode = '040000'.
        ls_entry-name = lv_directory.
        ls_entry-oid = zcl_hithub_object_id=>to_bytes( tree( lt_nested ) ).
      ELSE.
        ls_entry-mode = '100644'.
        ls_entry-name = ls_file-path.
        ls_entry-oid = zcl_hithub_object_id=>to_bytes( put(
          iv_type    = 'blob'
          iv_payload = cl_abap_codepage=>convert_to( ls_file-text ) ) ).
      ENDIF.
      APPEND ls_entry TO lt_entries.
    ENDLOOP.
    rv_oid = put(
      iv_type    = 'tree'
      iv_payload = zcl_hithub_tree_codec=>encode( lt_entries ) ).
  ENDMETHOD.

  METHOD commit.
    DATA ls_commit TYPE zcl_hithub_commit_codec=>ty_commit.
    DATA lv_parent TYPE string.

    ls_commit-tree = tree( it_files ).
    LOOP AT it_parents INTO lv_parent.
      APPEND lv_parent TO ls_commit-parents.
    ENDLOOP.
    ls_commit-author = 'Alice <alice@example.test> 100 +0000'.
    ls_commit-committer = ls_commit-author.
    ls_commit-message = 'fixture'.
    rv_oid = put(
      iv_type    = 'commit'
      iv_payload = zcl_hithub_commit_codec=>encode( ls_commit ) ).
  ENDMETHOD.

  METHOD merge.
    DATA(lo_merge) = NEW zcl_hithub_merge_tree(
      io_store         = mo_store
      iv_repository_id = c_repository
      iv_algorithm     = 'sha1' ).
    rs_result = lo_merge->merge(
      iv_target_oid = iv_target iv_source_oid = iv_source ).
  ENDMETHOD.

  METHOD keeps_changes_of_both_sides.
    DATA(lv_base) = commit( VALUE #(
      ( path = 'README.md' text = 'base' )
      ( path = 'src/a.txt' text = 'a' )
      ( path = 'src/b.txt' text = 'b' ) ) ).
    DATA(lv_target) = commit(
      it_files   = VALUE #(
        ( path = 'README.md' text = 'base' )
        ( path = 'main.txt' text = 'main' )
        ( path = 'src/a.txt' text = 'a from main' )
        ( path = 'src/b.txt' text = 'b' ) )
      it_parents = VALUE #( ( lv_base ) ) ).
    DATA(lv_source) = commit(
      it_files   = VALUE #(
        ( path = 'README.md' text = 'feature' )
        ( path = 'src/a.txt' text = 'a' )
        ( path = 'src/b.txt' text = 'b from feature' )
        ( path = 'new/c.txt' text = 'c' ) )
      it_parents = VALUE #( ( lv_base ) ) ).

    DATA(ls_result) = merge( iv_target = lv_target iv_source = lv_source ).
    cl_abap_unit_assert=>assert_initial( act = ls_result-reason ).
    cl_abap_unit_assert=>assert_true( act = ls_result-clean ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-tree_oid
      exp = tree( VALUE #(
        ( path = 'README.md' text = 'feature' )
        ( path = 'main.txt' text = 'main' )
        ( path = 'src/a.txt' text = 'a from main' )
        ( path = 'src/b.txt' text = 'b from feature' )
        ( path = 'new/c.txt' text = 'c' ) ) ) ).
    " The root and src are new, new/ is reused from the source.
    cl_abap_unit_assert=>assert_equals(
      act = lines( ls_result-objects ) exp = 2 ).
  ENDMETHOD.

  METHOD applies_deletions.
    DATA(lv_base) = commit( VALUE #(
      ( path = 'keep.txt' text = 'keep' )
      ( path = 'src/a.txt' text = 'a' )
      ( path = 'src/b.txt' text = 'b' ) ) ).
    DATA(lv_target) = commit(
      it_files   = VALUE #(
        ( path = 'keep.txt' text = 'keep' )
        ( path = 'src/b.txt' text = 'b' ) )
      it_parents = VALUE #( ( lv_base ) ) ).
    DATA(lv_source) = commit(
      it_files   = VALUE #(
        ( path = 'keep.txt' text = 'keep' )
        ( path = 'src/a.txt' text = 'a' ) )
      it_parents = VALUE #( ( lv_base ) ) ).

    " Each side deletes one file, which leaves no src directory at all.
    DATA(ls_result) = merge( iv_target = lv_target iv_source = lv_source ).
    cl_abap_unit_assert=>assert_true( act = ls_result-clean ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-tree_oid
      exp = tree( VALUE #( ( path = 'keep.txt' text = 'keep' ) ) ) ).
  ENDMETHOD.

  METHOD reports_edit_conflicts.
    DATA(lv_base) = commit( VALUE #(
      ( path = 'README.md' text = 'base' )
      ( path = 'src/a.txt' text = 'a' ) ) ).
    DATA(lv_target) = commit(
      it_files   = VALUE #(
        ( path = 'README.md' text = 'main' )
        ( path = 'src/a.txt' text = 'a from main' ) )
      it_parents = VALUE #( ( lv_base ) ) ).
    DATA(lv_source) = commit(
      it_files   = VALUE #(
        ( path = 'README.md' text = 'feature' )
        ( path = 'src/a.txt' text = 'a from feature' ) )
      it_parents = VALUE #( ( lv_base ) ) ).

    DATA(ls_result) = merge( iv_target = lv_target iv_source = lv_source ).
    cl_abap_unit_assert=>assert_false( act = ls_result-clean ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-reason
      exp = 'merge conflict in README.md, src/a.txt' ).
    cl_abap_unit_assert=>assert_initial( act = ls_result-objects ).
  ENDMETHOD.

  METHOD reports_delete_conflict.
    DATA(lv_base) = commit( VALUE #(
      ( path = 'keep.txt' text = 'keep' )
      ( path = 'src/a.txt' text = 'a' ) ) ).
    DATA(lv_target) = commit(
      it_files   = VALUE #( ( path = 'keep.txt' text = 'keep' ) )
      it_parents = VALUE #( ( lv_base ) ) ).
    DATA(lv_source) = commit(
      it_files   = VALUE #(
        ( path = 'keep.txt' text = 'keep' )
        ( path = 'src/a.txt' text = 'changed' ) )
      it_parents = VALUE #( ( lv_base ) ) ).

    DATA(ls_result) = merge( iv_target = lv_target iv_source = lv_source ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-reason
      exp = 'merge conflict in src/a.txt' ).
  ENDMETHOD.

  METHOD uses_the_latest_merge_base.
    " The feature merged main once already and main then reverted the change.
    " Merging against the older base would bring the reverted text back.
    DATA(lv_root) = commit( VALUE #( ( path = 'a.txt' text = 'old' ) ) ).
    DATA(lv_changed) = commit(
      it_files   = VALUE #( ( path = 'a.txt' text = 'new' ) )
      it_parents = VALUE #( ( lv_root ) ) ).
    DATA(lv_synced) = commit(
      it_files   = VALUE #(
        ( path = 'a.txt' text = 'new' )
        ( path = 'feature.txt' text = 'f' ) )
      it_parents = VALUE #( ( lv_root ) ( lv_changed ) ) ).
    DATA(lv_reverted) = commit(
      it_files   = VALUE #( ( path = 'a.txt' text = 'old' ) )
      it_parents = VALUE #( ( lv_changed ) ) ).

    DATA(ls_result) = merge( iv_target = lv_reverted iv_source = lv_synced ).
    cl_abap_unit_assert=>assert_true( act = ls_result-clean ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-tree_oid
      exp = tree( VALUE #(
        ( path = 'a.txt' text = 'old' )
        ( path = 'feature.txt' text = 'f' ) ) ) ).
  ENDMETHOD.

  METHOD rejects_ambiguous_base.
    DATA(lv_root) = commit( VALUE #( ( path = 'a.txt' text = 'a' ) ) ).
    DATA(lv_left) = commit(
      it_files   = VALUE #( ( path = 'a.txt' text = 'left' ) )
      it_parents = VALUE #( ( lv_root ) ) ).
    DATA(lv_right) = commit(
      it_files   = VALUE #( ( path = 'a.txt' text = 'right' ) )
      it_parents = VALUE #( ( lv_root ) ) ).
    DATA(lv_target) = commit(
      it_files   = VALUE #( ( path = 'a.txt' text = 'left' ) )
      it_parents = VALUE #( ( lv_left ) ( lv_right ) ) ).
    DATA(lv_source) = commit(
      it_files   = VALUE #( ( path = 'a.txt' text = 'right' ) )
      it_parents = VALUE #( ( lv_right ) ( lv_left ) ) ).

    DATA(ls_result) = merge( iv_target = lv_target iv_source = lv_source ).
    cl_abap_unit_assert=>assert_false( act = ls_result-clean ).
    cl_abap_unit_assert=>assert_true(
      act = xsdbool( ls_result-reason CS 'more than one merge base' ) ).
  ENDMETHOD.

  METHOD rejects_unrelated_history.
    DATA(lv_target) = commit( VALUE #( ( path = 'a.txt' text = 'a' ) ) ).
    DATA(lv_source) = commit( VALUE #( ( path = 'b.txt' text = 'b' ) ) ).

    DATA(ls_result) = merge( iv_target = lv_target iv_source = lv_source ).
    cl_abap_unit_assert=>assert_false( act = ls_result-clean ).
    cl_abap_unit_assert=>assert_equals(
      act = ls_result-reason
      exp = 'the branches have no common history' ).
  ENDMETHOD.

ENDCLASS.
