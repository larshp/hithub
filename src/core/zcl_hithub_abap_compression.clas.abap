CLASS zcl_hithub_abap_compression DEFINITION
  PUBLIC FINAL CREATE PUBLIC.

  PUBLIC SECTION.
    INTERFACES zif_hithub_compression.

  PRIVATE SECTION.
    "! Returns the length of the deflate data, which its checksum follows, or
    "! zero when the checksum is not found.
    CLASS-METHODS find_end
      IMPORTING
        iv_deflate       TYPE xstring
        iv_raw           TYPE xstring
      RETURNING
        VALUE(rv_length) TYPE i.

ENDCLASS.

CLASS zcl_hithub_abap_compression IMPLEMENTATION.

  METHOD zif_hithub_compression~compress.
    DATA lv_raw_compressed TYPE xstring.
    DATA lv_header TYPE xstring.
    DATA lv_checksum TYPE xstring.
    DATA lv_length TYPE i.

    CLEAR rv_compressed.
    cl_abap_gzip=>compress_binary(
      EXPORTING
        raw_in       = iv_data
      IMPORTING
        gzip_out     = lv_raw_compressed
        gzip_out_len = lv_length ).
    lv_header = CONV xstring( '789C' ).
    lv_checksum = zcl_hithub_adler32=>calculate( iv_data ).
    CONCATENATE lv_header lv_raw_compressed
      INTO rv_compressed IN BYTE MODE.
    CONCATENATE rv_compressed lv_checksum
      INTO rv_compressed IN BYTE MODE.
  ENDMETHOD.

  METHOD zif_hithub_compression~decompress.
    DATA lv_raw_compressed TYPE xstring.
    DATA lv_length TYPE i.

    CLEAR rv_decompressed.
    IF xstrlen( iv_data ) < 6.
      RETURN.
    ENDIF.
    lv_raw_compressed = iv_data+2.
    cl_abap_gzip=>decompress_binary(
      EXPORTING
        gzip_in     = lv_raw_compressed
      IMPORTING
        raw_out     = rv_decompressed
        raw_out_len = lv_length ).
  ENDMETHOD.

  METHOD zif_hithub_compression~decompress_stream.
    DATA lv_deflate TYPE xstring.
    DATA lv_raw TYPE xstring.
    DATA lv_compressed TYPE xstring.
    DATA lv_length TYPE i.

    CLEAR rs_result.
    IF xstrlen( iv_data ) < 6.
      RETURN.
    ENDIF.
    lv_deflate = iv_data+2.
    TRY.
        cl_abap_gzip=>decompress_binary(
          EXPORTING
            gzip_in     = lv_deflate
          IMPORTING
            raw_out     = lv_raw
            raw_out_len = lv_length ).
      CATCH cx_root.
        RETURN.
    ENDTRY.

    " The runtime does not tell where the stream ends. When the client has the
    " same compressor, compressing the data again gives the length.
    cl_abap_gzip=>compress_binary(
      EXPORTING
        raw_in       = lv_raw
      IMPORTING
        gzip_out     = lv_compressed
        gzip_out_len = lv_length ).
    lv_length = xstrlen( lv_compressed ).
    IF xstrlen( lv_deflate ) >= lv_length + 4
        AND lv_deflate(lv_length) = lv_compressed.
      rs_result-raw_data = lv_raw.
      rs_result-consumed_bytes = lv_length + 6.
      RETURN.
    ENDIF.

    lv_length = find_end( iv_deflate = lv_deflate iv_raw = lv_raw ).
    IF lv_length > 0.
      rs_result-raw_data = lv_raw.
      rs_result-consumed_bytes = lv_length + 6.
    ENDIF.
  ENDMETHOD.

  METHOD find_end.
    DATA lv_checksum TYPE xstring.
    DATA lv_prefix TYPE xstring.
    DATA lv_raw TYPE xstring.
    DATA lv_offset TYPE i.
    DATA lv_position TYPE i.
    DATA lv_length TYPE i.

    lv_checksum = zcl_hithub_adler32=>calculate( iv_raw ).
    lv_offset = 1.
    WHILE lv_offset < xstrlen( iv_deflate ).
      FIND FIRST OCCURRENCE OF lv_checksum
        IN SECTION OFFSET lv_offset OF iv_deflate IN BYTE MODE
        MATCH OFFSET lv_position.
      IF sy-subrc <> 0.
        RETURN.
      ENDIF.
      " The same bytes can be part of the compressed data.
      lv_prefix = iv_deflate(lv_position).
      CLEAR lv_raw.
      TRY.
          cl_abap_gzip=>decompress_binary(
            EXPORTING
              gzip_in     = lv_prefix
            IMPORTING
              raw_out     = lv_raw
              raw_out_len = lv_length ).
        CATCH cx_root.
          CLEAR lv_raw.
      ENDTRY.
      IF lv_raw = iv_raw.
        rv_length = lv_position.
        RETURN.
      ENDIF.
      lv_offset = lv_position + 1.
    ENDWHILE.
  ENDMETHOD.

ENDCLASS.
