CLASS zcl_hithub_merge_tree DEFINITION
  PUBLIC
  FINAL
  CREATE PUBLIC.

  PUBLIC SECTION.
    TYPES:
      BEGIN OF ty_result,
        clean    TYPE abap_bool,
        reason   TYPE string,
        tree_oid TYPE string,
        objects  TYPE zif_hithub_quarantine=>ty_objects,
      END OF ty_result.

    METHODS constructor
      IMPORTING
        io_store         TYPE REF TO zif_hithub_object_store
        iv_repository_id TYPE string
        iv_algorithm     TYPE string.

    "! Three-way merge of the trees of two commits against their merge base.
    "! Changes are combined per file: a file both sides changed differently is
    "! a conflict, its content is never combined.
    METHODS merge
      IMPORTING
        iv_target_oid    TYPE string
        iv_source_oid    TYPE string
      RETURNING
        VALUE(rs_result) TYPE ty_result
      RAISING
        cx_static_check.

  PRIVATE SECTION.
    CONSTANTS c_tree_mode TYPE string VALUE '040000'.
    CONSTANTS c_max_reported TYPE i VALUE 10.

    TYPES:
      ty_strings TYPE STANDARD TABLE OF string WITH EMPTY KEY,
      BEGIN OF ty_oid,
        oid TYPE string,
      END OF ty_oid,
      ty_oids TYPE HASHED TABLE OF ty_oid WITH UNIQUE KEY oid,
      BEGIN OF ty_commit,
        oid     TYPE string,
        tree    TYPE string,
        parents TYPE ty_strings,
      END OF ty_commit,
      ty_commits TYPE HASHED TABLE OF ty_commit WITH UNIQUE KEY oid,
      ty_entries TYPE HASHED TABLE OF zcl_hithub_tree_codec=>ty_entry
        WITH UNIQUE KEY name.

    DATA mo_store TYPE REF TO zif_hithub_object_store.
    DATA mv_repository_id TYPE string.
    DATA mv_algorithm TYPE string.
    DATA mt_commits TYPE ty_commits.
    DATA mt_objects TYPE zif_hithub_quarantine=>ty_objects.
    DATA mt_conflicts TYPE ty_strings.
    DATA mv_error TYPE string.

    METHODS read
      IMPORTING
        iv_oid            TYPE string
        iv_type           TYPE string
      RETURNING
        VALUE(rv_payload) TYPE xstring
      RAISING
        cx_static_check.

    METHODS commit
      IMPORTING
        iv_oid           TYPE string
      RETURNING
        VALUE(rs_commit) TYPE ty_commit
      RAISING
        cx_static_check.

    METHODS history
      IMPORTING
        iv_oid         TYPE string
      RETURNING
        VALUE(rt_oids) TYPE ty_oids
      RAISING
        cx_static_check.

    METHODS merge_bases
      IMPORTING
        iv_target_oid  TYPE string
        iv_source_oid  TYPE string
      RETURNING
        VALUE(rt_oids) TYPE ty_strings
      RAISING
        cx_static_check.

    METHODS entries
      IMPORTING
        iv_tree_oid       TYPE string
      RETURNING
        VALUE(rt_entries) TYPE ty_entries
      RAISING
        cx_static_check.

    METHODS merge_level
      IMPORTING
        iv_prefix          TYPE string
        iv_base            TYPE string
        iv_target          TYPE string
        iv_source          TYPE string
      RETURNING
        VALUE(rv_tree_oid) TYPE string
      RAISING
        cx_static_check.

    METHODS add_tree
      IMPORTING
        it_entries         TYPE zcl_hithub_tree_codec=>ty_entries
      RETURNING
        VALUE(rv_tree_oid) TYPE string
      RAISING
        cx_static_check.

    CLASS-METHODS tree_oid
      IMPORTING
        is_entry      TYPE zcl_hithub_tree_codec=>ty_entry
      RETURNING
        VALUE(rv_oid) TYPE string.
ENDCLASS.

CLASS zcl_hithub_merge_tree IMPLEMENTATION.

  METHOD constructor.
    mo_store = io_store.
    mv_repository_id = iv_repository_id.
    mv_algorithm = iv_algorithm.
  ENDMETHOD.

  METHOD merge.
    DATA lt_bases TYPE ty_strings.
    DATA lv_base TYPE string.
    DATA lv_path TYPE string.
    DATA lv_tree_oid TYPE string.
    DATA ls_base TYPE ty_commit.
    DATA ls_target TYPE ty_commit.
    DATA ls_source TYPE ty_commit.

    CLEAR: rs_result, mt_commits, mt_objects, mt_conflicts, mv_error.
    lt_bases = merge_bases(
      iv_target_oid = iv_target_oid iv_source_oid = iv_source_oid ).
    IF mv_error IS NOT INITIAL.
      rs_result-reason = mv_error.
      RETURN.
    ENDIF.
    " Guessing a base could silently bring back or drop changes, so anything
    " but one best common ancestor is left to a local merge.
    IF lines( lt_bases ) = 0.
      rs_result-reason = 'the branches have no common history'.
      RETURN.
    ELSEIF lines( lt_bases ) > 1.
      rs_result-reason = 'the branches have more than one merge base, merge them locally'.
      RETURN.
    ENDIF.
    READ TABLE lt_bases INDEX 1 INTO lv_base.
    ls_base = commit( lv_base ).
    ls_target = commit( iv_target_oid ).
    ls_source = commit( iv_source_oid ).

    lv_tree_oid = merge_level(
      iv_prefix = ''
      iv_base   = ls_base-tree
      iv_target = ls_target-tree
      iv_source = ls_source-tree ).
    IF mv_error IS NOT INITIAL.
      rs_result-reason = mv_error.
      RETURN.
    ENDIF.
    IF lines( mt_conflicts ) > 0.
      SORT mt_conflicts.
      LOOP AT mt_conflicts INTO lv_path.
        IF sy-tabix = 1.
          rs_result-reason = |merge conflict in { lv_path }|.
        ELSEIF sy-tabix > c_max_reported.
          rs_result-reason = |{ rs_result-reason } and more|.
          EXIT.
        ELSE.
          rs_result-reason = |{ rs_result-reason }, { lv_path }|.
        ENDIF.
      ENDLOOP.
      RETURN.
    ENDIF.
    rs_result-clean = abap_true.
    rs_result-tree_oid = lv_tree_oid.
    rs_result-objects = mt_objects.
  ENDMETHOD.

  METHOD read.
    DATA ls_key TYPE zif_hithub_object_store=>ty_object_key.
    DATA ls_object TYPE zif_hithub_object_store=>ty_object.

    CLEAR rv_payload.
    ls_key-repository_id = mv_repository_id.
    ls_key-algorithm = mv_algorithm.
    ls_key-oid = iv_oid.
    ls_object = mo_store->read( ls_key ).
    IF ls_object-type <> iv_type.
      mv_error = |{ iv_type } { iv_oid } could not be read|.
      RETURN.
    ENDIF.
    rv_payload = ls_object-payload.
  ENDMETHOD.

  METHOD commit.
    DATA ls_decoded TYPE zcl_hithub_commit_codec=>ty_commit.
    DATA lv_payload TYPE xstring.
    DATA lv_parent TYPE string.

    CLEAR rs_commit.
    READ TABLE mt_commits WITH TABLE KEY oid = iv_oid INTO rs_commit.
    IF sy-subrc = 0.
      RETURN.
    ENDIF.
    lv_payload = read( iv_oid = iv_oid iv_type = 'commit' ).
    IF mv_error IS NOT INITIAL.
      RETURN.
    ENDIF.
    ls_decoded = zcl_hithub_commit_codec=>decode( lv_payload ).
    IF ls_decoded-tree IS INITIAL.
      mv_error = |commit { iv_oid } is invalid|.
      RETURN.
    ENDIF.
    rs_commit-oid = iv_oid.
    rs_commit-tree = ls_decoded-tree.
    LOOP AT ls_decoded-parents INTO lv_parent.
      APPEND lv_parent TO rs_commit-parents.
    ENDLOOP.
    INSERT rs_commit INTO TABLE mt_commits.
  ENDMETHOD.

  METHOD history.
    DATA lt_pending TYPE ty_strings.
    DATA ls_commit TYPE ty_commit.
    DATA ls_oid TYPE ty_oid.
    DATA lv_parent TYPE string.
    DATA lv_index TYPE i.

    CLEAR rt_oids.
    APPEND iv_oid TO lt_pending.
    lv_index = 1.
    WHILE lv_index <= lines( lt_pending ).
      READ TABLE lt_pending INDEX lv_index INTO ls_oid-oid.
      lv_index = lv_index + 1.
      READ TABLE rt_oids WITH TABLE KEY oid = ls_oid-oid
        TRANSPORTING NO FIELDS.
      IF sy-subrc = 0.
        CONTINUE.
      ENDIF.
      INSERT ls_oid INTO TABLE rt_oids.
      ls_commit = commit( ls_oid-oid ).
      IF mv_error IS NOT INITIAL.
        RETURN.
      ENDIF.
      LOOP AT ls_commit-parents INTO lv_parent.
        APPEND lv_parent TO lt_pending.
      ENDLOOP.
    ENDWHILE.
  ENDMETHOD.

  METHOD merge_bases.
    DATA lt_target TYPE ty_oids.
    DATA lt_source TYPE ty_oids.
    DATA lt_common TYPE ty_oids.
    DATA lt_covered TYPE ty_oids.
    DATA ls_oid TYPE ty_oid.
    DATA ls_covered TYPE ty_oid.
    DATA ls_commit TYPE ty_commit.
    DATA lv_parent TYPE string.

    CLEAR rt_oids.
    lt_target = history( iv_target_oid ).
    IF mv_error IS NOT INITIAL.
      RETURN.
    ENDIF.
    lt_source = history( iv_source_oid ).
    IF mv_error IS NOT INITIAL.
      RETURN.
    ENDIF.
    LOOP AT lt_target INTO ls_oid.
      READ TABLE lt_source WITH TABLE KEY oid = ls_oid-oid
        TRANSPORTING NO FIELDS.
      IF sy-subrc = 0.
        INSERT ls_oid INTO TABLE lt_common.
      ENDIF.
    ENDLOOP.
    " Every ancestor of a common commit is common too, so a common commit is
    " a best merge base unless it is a parent of another common commit.
    LOOP AT lt_common INTO ls_oid.
      ls_commit = commit( ls_oid-oid ).
      LOOP AT ls_commit-parents INTO lv_parent.
        ls_covered-oid = lv_parent.
        INSERT ls_covered INTO TABLE lt_covered.
      ENDLOOP.
    ENDLOOP.
    LOOP AT lt_common INTO ls_oid.
      READ TABLE lt_covered WITH TABLE KEY oid = ls_oid-oid
        TRANSPORTING NO FIELDS.
      IF sy-subrc <> 0.
        APPEND ls_oid-oid TO rt_oids.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

  METHOD entries.
    DATA lt_decoded TYPE zcl_hithub_tree_codec=>ty_entries.
    DATA ls_entry TYPE zcl_hithub_tree_codec=>ty_entry.
    DATA lv_payload TYPE xstring.
    DATA lv_length TYPE i.

    CLEAR rt_entries.
    IF iv_tree_oid IS INITIAL.
      RETURN.
    ENDIF.
    lv_payload = read( iv_oid = iv_tree_oid iv_type = 'tree' ).
    IF mv_error IS NOT INITIAL OR lv_payload IS INITIAL.
      RETURN.
    ENDIF.
    lv_length = 20.
    IF mv_algorithm = 'sha256'.
      lv_length = 32.
    ENDIF.
    lt_decoded = zcl_hithub_tree_codec=>decode(
      iv_payload = lv_payload iv_oid_length = lv_length ).
    IF lines( lt_decoded ) = 0.
      mv_error = |tree { iv_tree_oid } is invalid|.
      RETURN.
    ENDIF.
    LOOP AT lt_decoded INTO ls_entry.
      INSERT ls_entry INTO TABLE rt_entries.
    ENDLOOP.
  ENDMETHOD.

  METHOD merge_level.
    DATA lt_base TYPE ty_entries.
    DATA lt_target TYPE ty_entries.
    DATA lt_source TYPE ty_entries.
    DATA lt_names TYPE ty_entries.
    DATA lt_merged TYPE zcl_hithub_tree_codec=>ty_entries.
    DATA ls_name TYPE zcl_hithub_tree_codec=>ty_entry.
    DATA ls_base TYPE zcl_hithub_tree_codec=>ty_entry.
    DATA ls_target TYPE zcl_hithub_tree_codec=>ty_entry.
    DATA ls_source TYPE zcl_hithub_tree_codec=>ty_entry.
    DATA ls_merged TYPE zcl_hithub_tree_codec=>ty_entry.
    DATA lv_oid TYPE string.

    CLEAR rv_tree_oid.
    IF iv_target = iv_source OR iv_source = iv_base.
      rv_tree_oid = iv_target.
      RETURN.
    ELSEIF iv_target = iv_base.
      rv_tree_oid = iv_source.
      RETURN.
    ENDIF.

    lt_base = entries( iv_base ).
    lt_target = entries( iv_target ).
    lt_source = entries( iv_source ).
    IF mv_error IS NOT INITIAL.
      RETURN.
    ENDIF.
    " A name only the base has was deleted on both sides and stays deleted.
    lt_names = lt_target.
    LOOP AT lt_source INTO ls_name.
      INSERT ls_name INTO TABLE lt_names.
    ENDLOOP.

    LOOP AT lt_names INTO ls_name.
      CLEAR: ls_base, ls_target, ls_source, ls_merged.
      READ TABLE lt_base WITH TABLE KEY name = ls_name-name INTO ls_base.
      READ TABLE lt_target WITH TABLE KEY name = ls_name-name INTO ls_target.
      READ TABLE lt_source WITH TABLE KEY name = ls_name-name INTO ls_source.

      " An entry that does not exist is initial, so these comparisons cover
      " additions and deletions as well as changes.
      IF ls_target = ls_source OR ls_source = ls_base.
        ls_merged = ls_target.
      ELSEIF ls_target = ls_base.
        ls_merged = ls_source.
      ELSEIF ( ls_base IS INITIAL OR ls_base-mode = c_tree_mode )
          AND ( ls_target IS INITIAL OR ls_target-mode = c_tree_mode )
          AND ( ls_source IS INITIAL OR ls_source-mode = c_tree_mode ).
        lv_oid = merge_level(
          iv_prefix = |{ iv_prefix }{ ls_name-name }/|
          iv_base   = tree_oid( ls_base )
          iv_target = tree_oid( ls_target )
          iv_source = tree_oid( ls_source ) ).
        IF mv_error IS NOT INITIAL.
          RETURN.
        ENDIF.
        IF lv_oid IS NOT INITIAL.
          ls_merged-mode = c_tree_mode.
          ls_merged-name = ls_name-name.
          ls_merged-oid = zcl_hithub_object_id=>to_bytes( lv_oid ).
        ENDIF.
      ELSE.
        APPEND |{ iv_prefix }{ ls_name-name }| TO mt_conflicts.
      ENDIF.
      IF ls_merged IS NOT INITIAL.
        APPEND ls_merged TO lt_merged.
      ENDIF.
    ENDLOOP.

    " Git has no empty directories, only an empty root.
    IF lines( lt_merged ) = 0 AND iv_prefix IS NOT INITIAL.
      RETURN.
    ENDIF.
    rv_tree_oid = add_tree( lt_merged ).
  ENDMETHOD.

  METHOD add_tree.
    DATA ls_object TYPE zif_hithub_object_store=>ty_object.

    ls_object-type = 'tree'.
    ls_object-payload = zcl_hithub_tree_codec=>encode( it_entries ).
    ls_object-size = xstrlen( ls_object-payload ).
    ls_object-key-repository_id = mv_repository_id.
    ls_object-key-algorithm = mv_algorithm.
    ls_object-key-oid = zcl_hithub_object_id=>calculate(
      iv_algorithm = mv_algorithm
      iv_type      = ls_object-type
      iv_payload   = ls_object-payload ).
    APPEND ls_object TO mt_objects.
    rv_tree_oid = ls_object-key-oid.
  ENDMETHOD.

  METHOD tree_oid.
    CLEAR rv_oid.
    IF is_entry IS NOT INITIAL.
      rv_oid = zcl_hithub_object_id=>from_bytes( is_entry-oid ).
    ENDIF.
  ENDMETHOD.

ENDCLASS.
