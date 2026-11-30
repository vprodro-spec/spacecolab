-- scl386 · Η σελίδα ομάδας βλέπει τα προϊόντα της συμφωνίας από τη νέα λίστα (k3.products).
-- Από τη v343 το παλιό πεδίο κειμένου «products» μένει άδειο στις νέες συμφωνίες, ώστε τα προϊόντα να μην αγγίζουν
-- χρεώσεις, κλείδωμα και «έγινε» των Κεντρικών. Η scl375_staff_get διάβαζε μόνο το παλιό πεδίο.
-- Αλλαγή: σε κάθε συμφωνία προστίθεται το κλειδί k3p = [{n: όνομα, s: σειρά}] (έως 80). Μόνο ανάγνωση· τίποτα δεν γράφεται.
DO $mig$
DECLARE src text; old_frag text := 'scl_private.ph375_pick(d->''raw_json'', rk))';
 new_frag text := 'scl_private.ph375_pick(d->''raw_json'', rk) || jsonb_build_object(''k3p'',(SELECT coalesce(jsonb_agg(jsonb_build_object(''n'',q.x->>''name'',''s'',q.x->>''s'') ORDER BY q.o),''[]''::jsonb) FROM jsonb_array_elements(CASE WHEN jsonb_typeof(d->''raw_json''->''k3''->''products'')=''array'' THEN d->''raw_json''->''k3''->''products'' ELSE ''[]''::jsonb END) WITH ORDINALITY q(x,o) WHERE q.o<=80)))';
BEGIN
 SELECT pg_get_functiondef('public.scl375_staff_get(text)'::regprocedure) INTO src;
 IF position('''k3p''' IN src)>0 THEN RAISE NOTICE 'scl386: υπάρχει ήδη'; RETURN; END IF;
 IF position(old_frag IN src)=0 THEN RAISE EXCEPTION 'scl386: δεν βρέθηκε το σημείο στη scl375_staff_get· δεν άλλαξε τίποτα'; END IF;
 EXECUTE replace(src, old_frag, new_frag);
END $mig$;
