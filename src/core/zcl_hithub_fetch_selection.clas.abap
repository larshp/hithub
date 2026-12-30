CLASS zcl_hithub_fetch_selection DEFINITION
  PUBLIC FINAL CREATE PUBLIC.

  PUBLIC SECTION.
    TYPES:
      BEGIN OF ty_result,
        objects    TYPE zcl_hithub_pack_codec=>ty_objects,
        shallows   TYPE zcl_hithub_v2_fetch=>ty_lines,
        unshallows TYPE zcl_hithub_v2_fetch=>ty_lines,
        valid      TYPE abap_bool,
      END OF ty_result.

    METHODS constructor
      IMPORTING
        io_reader        TYPE REF TO zcl_hithub_object_reader
        iv_repository_id TYPE string.

    "! Picks the objects a protocol v2 fetch returns, and the commits where a
    "! deepen argument cuts the history off. The result is not valid when
    "! deepen-not names an unknown reference.
    METHODS select
      IMPORTING
        is_request       TYPE zcl_hithub_v2_fetch=>ty_request
        it_references    TYPE zif_hithub_metadata_store=>ty_references OPTIONAL
      RETURNING
        VALUE(rs_result) TYPE ty_result
      RAISING
        cx_static_check.

  PRIVATE SECTION.
    TYPES:
      ty_oids TYPE HASHED TABLE OF string WITH UNIQUE KEY table_line,
      BEGIN OF ty_commit,
        oid     TYPE string,
        found   TYPE abap_bool,
        tree    TYPE string,
        parents TYPE zcl_hithub_commit_codec=>ty_parents,
        time    TYPE int8,
      END OF ty_commit,
      ty_commits TYPE HASHED TABLE OF ty_commit WITH UNIQUE KEY oid,
      BEGIN OF ty_step,
        oid   TYPE string,
        depth TYPE int8,
      END OF ty_step,
      ty_steps TYPE STANDARD TABLE OF ty_step WITH EMPTY KEY.

    DATA mo_reader TYPE REF TO zcl_hithub_object_reader.
    DATA mv_repository_id TYPE string.
    DATA ms_request TYPE zcl_hithub_v2_fetch=>ty_request.
    DATA mt_commits TYPE ty_commits.
    DATA mt_selected TYPE ty_oids.
    DATA mt_order TYPE zcl_hithub_v2_fetch=>ty_lines.
    DATA mt_excluded TYPE ty_oids.
    DATA mt_client_shallows TYPE ty_oids.
    DATA mt_sent TYPE ty_oids.
    DATA mt_objects TYPE zcl_hithub_pack_codec=>ty_objects.

    METHODS read
      IMPORTING
        iv_oid           TYPE string
      RETURNING
        VALUE(rs_object) TYPE zif_hithub_object_store=>ty_object
      RAISING
        cx_static_check.

    METHODS read_commit
      IMPORTING
        iv_oid           TYPE string
      RETURNING
        VALUE(rs_commit) TYPE ty_commit
      RAISING
        cx_static_check.

    METHODS exclude_history
      IMPORTING
        iv_oid TYPE string
      RAISING
        cx_static_check.

    "! Follows the parents of the given commits. A step with a depth is counted
    "! up to iv_limit, one without is followed until the history ends, or, with
    "! iv_stop_at_shallows, until the client's own history ends.
    METHODS walk
      IMPORTING
        it_start            TYPE ty_steps
        iv_limit            TYPE int8
        iv_stop_at_shallows TYPE abap_bool
      RETURNING
        VALUE(rt_stopped)   TYPE ty_steps
      RAISING
        cx_static_check.

    METHODS is_cut_off
      IMPORTING
        iv_oid        TYPE string
      RETURNING
        VALUE(rv_cut) TYPE abap_bool
      RAISING
        cx_static_check.

    METHODS add_object
      IMPORTING
        is_object TYPE zif_hithub_object_store=>ty_object.

    METHODS add_tree
      IMPORTING
        iv_oid TYPE string
      RAISING
        cx_static_check.

    CLASS-METHODS resolve
      IMPORTING
        iv_name       TYPE string
        it_references TYPE zif_hithub_metadata_store=>ty_references
      RETURNING
        VALUE(rv_oid) TYPE string.

ENDCLASS.

CLASS zcl_hithub_fetch_selection IMPLEMENTATION.

  METHOD constructor.
    mo_reader = io_reader.
    mv_repository_id = iv_repository_id.
  ENDMETHOD.

  METHOD select.
    DATA lt_start TYPE ty_steps.
    DATA lt_stopped TYPE ty_steps.
    DATA ls_step TYPE ty_step.
    DATA lt_trees TYPE zcl_hithub_v2_fetch=>ty_lines.
    DATA ls_object TYPE zif_hithub_object_store=>ty_object.
    DATA ls_commit TYPE ty_commit.
    DATA lv_oid TYPE string.
    DATA lv_name TYPE string.
    DATA lv_parent TYPE string.
    DATA lv_absolute TYPE abap_bool.
    DATA lv_complete TYPE abap_bool.

    CLEAR: rs_result, mt_commits, mt_selected, mt_order, mt_excluded,
      mt_client_shallows, mt_sent, mt_objects.
    ms_request = is_request.

    LOOP AT is_request-shallows INTO lv_oid.
      INSERT lv_oid INTO TABLE mt_client_shallows.
    ENDLOOP.
    LOOP AT is_request-deepen_not INTO lv_name.
      lv_oid = resolve( iv_name = lv_name it_references = it_references ).
      IF lv_oid IS INITIAL.
        RETURN.
      ENDIF.
      exclude_history( lv_oid ).
    ENDLOOP.

    " A depth is counted from the wanted commits, or, when it is relative,
    " from where the client's history ends.
    lv_absolute = xsdbool( is_request-deepen = abap_true
      AND is_request-deepen_relative = abap_false ).

    LOOP AT is_request-wants INTO lv_oid.
      ls_object = read( lv_oid ).
      WHILE ls_object-type = 'tag'.
        add_object( ls_object ).
        DATA(ls_tag) = zcl_hithub_tag_codec=>decode( ls_object-payload ).
        ls_object = read( ls_tag-object ).
      ENDWHILE.
      CASE ls_object-type.
        WHEN 'commit'.
          CLEAR ls_step.
          ls_step-oid = ls_object-key-oid.
          IF lv_absolute = abap_true AND is_request-depth > 0.
            ls_step-depth = 1.
          ENDIF.
          APPEND ls_step TO lt_start.
        WHEN 'tree'.
          APPEND ls_object-key-oid TO lt_trees.
        WHEN 'blob'.
          add_object( ls_object ).
      ENDCASE.
    ENDLOOP.

    lt_stopped = walk(
      it_start            = lt_start
      iv_limit            = is_request-depth
      iv_stop_at_shallows = xsdbool( lv_absolute = abap_false ) ).
    IF is_request-deepen = abap_true AND lv_absolute = abap_false
        AND is_request-depth > 0.
      walk(
        it_start            = lt_stopped
        iv_limit            = is_request-depth + 1
        iv_stop_at_shallows = abap_false ).
    ENDIF.

    LOOP AT mt_order INTO lv_oid.
      ls_commit = read_commit( lv_oid ).
      add_object( read( lv_oid ) ).
      add_tree( ls_commit-tree ).
      IF is_request-deepen = abap_false.
        CONTINUE.
      ENDIF.
      lv_complete = abap_true.
      LOOP AT ls_commit-parents INTO lv_parent.
        IF NOT line_exists( mt_selected[ table_line = lv_parent ] ).
          lv_complete = abap_false.
          EXIT.
        ENDIF.
      ENDLOOP.
      " The client keeps its shallow commits until it is told otherwise, so
      " only the changes are reported.
      IF line_exists( mt_client_shallows[ table_line = lv_oid ] ).
        IF lv_complete = abap_true.
          APPEND lv_oid TO rs_result-unshallows.
        ENDIF.
      ELSEIF lv_complete = abap_false.
        APPEND lv_oid TO rs_result-shallows.
      ENDIF.
    ENDLOOP.
    LOOP AT lt_trees INTO lv_oid.
      add_tree( lv_oid ).
    ENDLOOP.

    rs_result-objects = mt_objects.
    rs_result-valid = abap_true.
  ENDMETHOD.

  METHOD walk.
    DATA lt_steps TYPE ty_steps.
    DATA ls_step TYPE ty_step.
    DATA ls_next TYPE ty_step.
    DATA ls_commit TYPE ty_commit.
    DATA lv_parent TYPE string.
    DATA lv_index TYPE i.

    LOOP AT it_start INTO ls_step.
      IF NOT line_exists( mt_selected[ table_line = ls_step-oid ] ).
        INSERT ls_step-oid INTO TABLE mt_selected.
        APPEND ls_step-oid TO mt_order.
      ENDIF.
      APPEND ls_step TO lt_steps.
    ENDLOOP.

    " First in, first out: a commit is reached over its shortest path first.
    lv_index = 1.
    WHILE lv_index <= lines( lt_steps ).
      READ TABLE lt_steps INTO ls_step INDEX lv_index.
      lv_index = lv_index + 1.
      IF ls_step-depth > 0 AND ls_step-depth >= iv_limit.
        CONTINUE.
      ENDIF.
      IF iv_stop_at_shallows = abap_true
          AND line_exists( mt_client_shallows[ table_line = ls_step-oid ] ).
        ls_step-depth = 1.
        APPEND ls_step TO rt_stopped.
        CONTINUE.
      ENDIF.
      " Only a wanted commit can be here although it is cut off itself.
      IF is_cut_off( ls_step-oid ) = abap_true.
        CONTINUE.
      ENDIF.
      ls_commit = read_commit( ls_step-oid ).
      LOOP AT ls_commit-parents INTO lv_parent.
        IF line_exists( mt_selected[ table_line = lv_parent ] )
            OR is_cut_off( lv_parent ) = abap_true.
          CONTINUE.
        ENDIF.
        INSERT lv_parent INTO TABLE mt_selected.
        APPEND lv_parent TO mt_order.
        CLEAR ls_next.
        ls_next-oid = lv_parent.
        IF ls_step-depth > 0.
          ls_next-depth = ls_step-depth + 1.
        ENDIF.
        APPEND ls_next TO lt_steps.
      ENDLOOP.
    ENDWHILE.
  ENDMETHOD.

  METHOD is_cut_off.
    DATA ls_commit TYPE ty_commit.

    ls_commit = read_commit( iv_oid ).
    rv_cut = xsdbool( ls_commit-found = abap_false
      OR ls_commit-time < ms_request-deepen_since
      OR line_exists( mt_excluded[ table_line = iv_oid ] ) ).
  ENDMETHOD.

  METHOD exclude_history.
    DATA lt_queue TYPE zcl_hithub_v2_fetch=>ty_lines.
    DATA ls_object TYPE zif_hithub_object_store=>ty_object.
    DATA ls_commit TYPE ty_commit.
    DATA lv_oid TYPE string.
    DATA lv_index TYPE i.

    ls_object = read( iv_oid ).
    WHILE ls_object-type = 'tag'.
      DATA(ls_tag) = zcl_hithub_tag_codec=>decode( ls_object-payload ).
      ls_object = read( ls_tag-object ).
    ENDWHILE.
    APPEND ls_object-key-oid TO lt_queue.
    lv_index = 1.
    WHILE lv_index <= lines( lt_queue ).
      READ TABLE lt_queue INTO lv_oid INDEX lv_index.
      lv_index = lv_index + 1.
      INSERT lv_oid INTO TABLE mt_excluded.
      IF sy-subrc <> 0.
        CONTINUE.
      ENDIF.
      ls_commit = read_commit( lv_oid ).
      APPEND LINES OF ls_commit-parents TO lt_queue.
    ENDWHILE.
  ENDMETHOD.

  METHOD read.
    DATA ls_key TYPE zif_hithub_object_store=>ty_object_key.

    ls_key-repository_id = mv_repository_id.
    ls_key-algorithm = 'sha1'.
    ls_key-oid = iv_oid.
    rs_object = mo_reader->read( ls_key ).
  ENDMETHOD.

  METHOD read_commit.
    DATA ls_object TYPE zif_hithub_object_store=>ty_object.
    DATA ls_decoded TYPE zcl_hithub_commit_codec=>ty_commit.
    DATA ls_identity TYPE zcl_hithub_commit_identity=>ty_identity.

    READ TABLE mt_commits INTO rs_commit WITH TABLE KEY oid = iv_oid.
    IF sy-subrc = 0.
      RETURN.
    ENDIF.
    CLEAR rs_commit.
    rs_commit-oid = iv_oid.
    ls_object = read( iv_oid ).
    IF ls_object-type = 'commit'.
      ls_decoded = zcl_hithub_commit_codec=>decode( ls_object-payload ).
      ls_identity = zcl_hithub_commit_identity=>parse( ls_decoded-committer ).
      rs_commit-found = abap_true.
      rs_commit-tree = ls_decoded-tree.
      rs_commit-parents = ls_decoded-parents.
      rs_commit-time = ls_identity-unix_seconds.
    ENDIF.
    INSERT rs_commit INTO TABLE mt_commits.
  ENDMETHOD.

  METHOD add_object.
    IF is_object-key-oid IS INITIAL.
      RETURN.
    ENDIF.
    INSERT is_object-key-oid INTO TABLE mt_sent.
    IF sy-subrc = 0.
      APPEND is_object TO mt_objects.
    ENDIF.
  ENDMETHOD.

  METHOD add_tree.
    DATA lt_queue TYPE zcl_hithub_v2_fetch=>ty_lines.
    DATA lt_entries TYPE zcl_hithub_tree_codec=>ty_entries.
    DATA ls_entry TYPE zcl_hithub_tree_codec=>ty_entry.
    DATA ls_object TYPE zif_hithub_object_store=>ty_object.
    DATA lv_oid TYPE string.
    DATA lv_index TYPE i.

    APPEND iv_oid TO lt_queue.
    lv_index = 1.
    WHILE lv_index <= lines( lt_queue ).
      READ TABLE lt_queue INTO lv_oid INDEX lv_index.
      lv_index = lv_index + 1.
      IF line_exists( mt_sent[ table_line = lv_oid ] ).
        CONTINUE.
      ENDIF.
      ls_object = read( lv_oid ).
      add_object( ls_object ).
      IF ls_object-type <> 'tree'.
        CONTINUE.
      ENDIF.
      lt_entries = zcl_hithub_tree_codec=>decode( ls_object-payload ).
      LOOP AT lt_entries INTO ls_entry.
        " A submodule entry names a commit of another repository.
        IF ls_entry-mode = '160000'
            OR ( ms_request-omit_blobs = abap_true
              AND ls_entry-mode <> '040000' ).
          CONTINUE.
        ENDIF.
        APPEND zcl_hithub_object_id=>from_bytes( ls_entry-oid ) TO lt_queue.
      ENDLOOP.
    ENDWHILE.
  ENDMETHOD.

  METHOD resolve.
    DATA lt_names TYPE zcl_hithub_v2_fetch=>ty_lines.
    DATA lv_name TYPE string.
    DATA ls_reference TYPE zif_hithub_metadata_store=>ty_reference.

    " The order Git resolves a short reference name in.
    APPEND iv_name TO lt_names.
    APPEND |refs/{ iv_name }| TO lt_names.
    APPEND |refs/tags/{ iv_name }| TO lt_names.
    APPEND |refs/heads/{ iv_name }| TO lt_names.
    LOOP AT lt_names INTO lv_name.
      READ TABLE it_references INTO ls_reference WITH KEY name = lv_name.
      IF sy-subrc = 0.
        rv_oid = ls_reference-oid.
        RETURN.
      ENDIF.
    ENDLOOP.
  ENDMETHOD.

ENDCLASS.
