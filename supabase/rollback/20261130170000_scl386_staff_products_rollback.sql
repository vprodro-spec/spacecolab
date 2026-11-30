-- rollback scl386: βγάζει το k3p από τη scl375_staff_get. Τίποτα άλλο δεν είχε αλλάξει.
DO $mig$
DECLARE src text; a integer; b integer;
BEGIN
 SELECT pg_get_functiondef('public.scl375_staff_get(text)'::regprocedure) INTO src;
 a := position(' || jsonb_build_object(''k3p''' IN src);
 IF a=0 THEN RAISE NOTICE 'scl386 rollback: δεν υπάρχει k3p'; RETURN; END IF;
 b := position('WHERE q.o<=80)))' IN src);
 IF b=0 OR b<a THEN RAISE EXCEPTION 'scl386 rollback: απρόσμενη μορφή· δεν άλλαξε τίποτα'; END IF;
 EXECUTE substr(src,1,a-1) || ')' || substr(src, b+length('WHERE q.o<=80)))'));
END $mig$;
