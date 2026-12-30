CLASS zcl_hithub_adler32 DEFINITION
  PUBLIC FINAL CREATE PUBLIC.

  PUBLIC SECTION.
    CLASS-METHODS calculate
      IMPORTING
        iv_data            TYPE xstring
      RETURNING
        VALUE(rv_checksum) TYPE xstring.

ENDCLASS.

CLASS zcl_hithub_adler32 IMPLEMENTATION.

  METHOD calculate.
    " The checksum is two sums modulo 65521: a of the bytes, and b of every
    " value a takes. With this many bytes in a block b fits into type i, so
    " the remainder is only needed once per block.
    CONSTANTS lc_block TYPE i VALUE 3800.
    CONSTANTS lc_modulus TYPE i VALUE 65521.
    DATA lv_a TYPE i VALUE 1.
    DATA lv_b TYPE i.
    DATA lv_length TYPE i.
    DATA lv_offset TYPE i.
    DATA lv_count TYPE i.
    DATA lv_pair TYPE x LENGTH 2.
    DATA lv_value TYPE i.
    DATA lv_first TYPE i.
    DATA lv_byte TYPE x LENGTH 1.
    DATA lv_high TYPE x LENGTH 2.
    DATA lv_low TYPE x LENGTH 2.

    lv_length = xstrlen( iv_data ).
    WHILE lv_offset < lv_length.
      lv_count = nmin( val1 = lc_block val2 = lv_length - lv_offset ).
      " Two bytes at a time, value = 256 * first + second:
      " a grows by first + second, and b by 2 * a + 2 * first + second.
      DO lv_count DIV 2 TIMES.
        lv_pair = iv_data+lv_offset(2).
        lv_value = lv_pair.
        lv_first = lv_value DIV 256.
        lv_b = lv_b + 2 * lv_a + lv_value - 254 * lv_first.
        lv_a = lv_a + lv_value - 255 * lv_first.
        lv_offset = lv_offset + 2.
      ENDDO.
      IF lv_count MOD 2 = 1.
        lv_byte = iv_data+lv_offset(1).
        lv_value = lv_byte.
        lv_a = lv_a + lv_value.
        lv_b = lv_b + lv_a.
        lv_offset = lv_offset + 1.
      ENDIF.
      lv_a = lv_a MOD lc_modulus.
      lv_b = lv_b MOD lc_modulus.
    ENDWHILE.

    lv_high = lv_b.
    lv_low = lv_a.
    CONCATENATE lv_high lv_low INTO rv_checksum IN BYTE MODE.
  ENDMETHOD.

ENDCLASS.
