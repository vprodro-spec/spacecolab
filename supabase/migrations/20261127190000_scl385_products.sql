-- scl385 · Κ6α · Προϊόντα στην τοπική συμφωνία
-- Νέος πίνακας προϊόντων (από το αρχείο κωδικών, χωρίς πωλήσεις/τιμές), φόρτωση από τα Κεντρικά με κουμπί,
-- ανάγνωση από το φαρμακείο μόνο για τα Brands της συμφωνίας, και λίστα «Προϊόντα που δεν βρέθηκαν».
-- Δεν αλλάζει κανέναν υπάρχοντα πίνακα και καμία υπάρχουσα συνάρτηση.

-- Ίδια κανονικοποίηση με τη σελίδα: κεφαλαία, χωρίς τόνους, ελληνικά -> λατινικά.
-- Λέξη με ανάμεικτα γράμματα (π.χ. «ΤΟLERANCE» με ελληνικό Τ) διαβάζεται με τα όμοια στο μάτι γράμματα.
CREATE OR REPLACE FUNCTION scl_private.k6_norm(p text)
 RETURNS text LANGUAGE plpgsql IMMUTABLE SET search_path TO ''
AS $function$
DECLARE s text; t text; o text:='';
BEGIN
 s:=translate(upper(coalesce(p,'')),'ΆΈΉΊΌΎΏΪΫ','ΑΕΗΙΟΥΩΙΥ');
 s:=regexp_replace(s,'[^A-Z0-9Α-Ω\+]+',' ','g');
 FOREACH t IN ARRAY regexp_split_to_array(btrim(s),' +') LOOP
  IF t ~ '[A-Z]' AND t ~ '[Α-Ω]' THEN
   t:=translate(t,'ΑΒΕΖΗΙΚΜΝΟΡΤΥΧ','ABEZHIKMNOPTYX');
  END IF;
  IF t ~ '[Α-Ω]' THEN
   t:=replace(replace(replace(t,'ΟΥ','OU'),'Θ','TH'),'Ψ','PS');
   t:=translate(t,'ΑΒΓΔΕΖΗΙΚΛΜΝΞΟΠΡΣΤΥΦΧΩ','AVGDEZIIKLMNXOPRSTYFXO');
  END IF;
  t:=regexp_replace(t,'([A-Z])\1+','\1','g');   -- διπλά γράμματα μετράνε μία φορά («ΑΝΤΙΗΛΙΑΚΑ» = «αντηλιακά»)
  o:=o||' '||t;
 END LOOP;
 RETURN btrim(o);
END $function$;

CREATE TABLE scl_private.mk_product(
 code text PRIMARY KEY CHECK (code ~ '^[0-9A-Za-z\-\.]{1,20}$'),
 descr text NOT NULL CHECK (length(descr) BETWEEN 1 AND 120),
 brand_name text NOT NULL DEFAULT '',
 brand_id integer REFERENCES scl_private.mk_brand(id) ON DELETE SET NULL,
 category text NOT NULL DEFAULT '',
 subcategory text NOT NULL DEFAULT '',
 series text NOT NULL DEFAULT '',
 barcodes text[] NOT NULL DEFAULT '{}',
 skey text NOT NULL DEFAULT '',          -- κανονικοποιημένο κείμενο για την αναζήτηση
 active boolean NOT NULL DEFAULT true,   -- false = έλειπε από το τελευταίο αρχείο· δεν σβήνεται
 run text NOT NULL DEFAULT '',
 updated_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX mk_product_brand ON scl_private.mk_product(brand_id) WHERE active;
CREATE INDEX mk_product_barcodes ON scl_private.mk_product USING gin(barcodes);
ALTER TABLE scl_private.mk_product ENABLE ROW LEVEL SECURITY;

-- Ό,τι έγραψε το φαρμακείο με ελεύθερο χέρι («Δεν το βρίσκω»).
CREATE TABLE scl_private.mk_product_missing(
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
 pharmacy_id uuid NOT NULL,
 brand_id integer REFERENCES scl_private.mk_brand(id) ON DELETE SET NULL,
 brand_name text NOT NULL DEFAULT '',
 txt text NOT NULL CHECK (length(txt) BETWEEN 2 AND 120),
 status text NOT NULL DEFAULT 'open' CHECK (status IN ('open','done')),
 created_at timestamptz NOT NULL DEFAULT now(),
 resolved_at timestamptz,
 UNIQUE(pharmacy_id,brand_name,txt)
);
ALTER TABLE scl_private.mk_product_missing ENABLE ROW LEVEL SECURITY;

-- Κεντρικά: τι υπάρχει τώρα, για την προεπισκόπηση πριν τη φόρτωση (κωδικός + αποτύπωμα γραμμής).
CREATE OR REPLACE FUNCTION public.scl385_hq_products_state(p_hq_key text)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
BEGIN
 PERFORM public.scl290_assert_hq(p_hq_key);
 RETURN jsonb_build_object(
  'total',(SELECT count(*) FROM scl_private.mk_product WHERE active),
  'inactive',(SELECT count(*) FROM scl_private.mk_product WHERE NOT active),
  'no_brand',(SELECT count(*) FROM scl_private.mk_product WHERE active AND brand_id IS NULL),
  'updated_at',(SELECT max(updated_at) FROM scl_private.mk_product),
  'rows',(SELECT coalesce(jsonb_agg(jsonb_build_array(p.code,md5(concat_ws('|',p.descr,p.brand_name,p.category,p.subcategory,p.series,array_to_string(p.barcodes,','))),p.active)),'[]'::jsonb) FROM scl_private.mk_product p),
  'brands',(SELECT coalesce(jsonb_agg(upper(b.name)),'[]'::jsonb) FROM scl_private.mk_brand b),
  'missing',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',m.id,'brand',m.brand_name,'txt',m.txt,'at',m.created_at,'pharmacy',g.name) ORDER BY m.created_at DESC),'[]'::jsonb)
     FROM scl_private.mk_product_missing m LEFT JOIN public.scl290_registry g ON g.pharmacy_id=m.pharmacy_id WHERE m.status='open'));
END $function$;

-- Κεντρικά: φόρτωση σε δόσεις. p_rows = [[κωδικός, περιγραφή, brand, κατηγορία, υποκατηγορία, σειρά, [barcodes]],…]
-- Η τελευταία δόση (p_done) σημειώνει ως ανενεργά όσα δεν ήρθαν σε αυτή τη φόρτωση· τίποτα δεν σβήνεται.
CREATE OR REPLACE FUNCTION public.scl385_hq_products_load(p_hq_key text, p_run text, p_rows jsonb, p_done boolean DEFAULT false)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE n integer:=0; off integer:=0;
BEGIN
 PERFORM public.scl290_assert_hq(p_hq_key);
 IF coalesce(p_run,'') !~ '^[0-9A-Za-z\-]{8,40}$' OR jsonb_typeof(p_rows)<>'array' OR jsonb_array_length(p_rows)>3000 THEN RAISE EXCEPTION 'PRODUCTS_FORMAT' USING ERRCODE='22023'; END IF;
 INSERT INTO scl_private.mk_product AS t(code,descr,brand_name,brand_id,category,subcategory,series,barcodes,skey,active,run,updated_at)
 SELECT z.code,z.descr,z.brand,(SELECT b.id FROM scl_private.mk_brand b WHERE upper(b.name)=upper(z.brand) LIMIT 1),z.cat,z.sub,z.series,z.bc,
        scl_private.k6_norm(z.descr)||' | '||scl_private.k6_norm(z.sub||' '||z.cat),true,p_run,now()
 FROM (SELECT DISTINCT ON (btrim(r->>0)) btrim(r->>0) code,left(regexp_replace(btrim(r->>1),'\s+',' ','g'),120) descr,
         left(regexp_replace(btrim(coalesce(r->>2,'')),'\s+',' ','g'),80) brand,left(btrim(coalesce(r->>3,'')),80) cat,left(btrim(coalesce(r->>4,'')),80) sub,
         left(btrim(coalesce(r->>5,'')),40) series,
         ARRAY(SELECT DISTINCT x FROM jsonb_array_elements_text(CASE WHEN jsonb_typeof(r->6)='array' THEN r->6 ELSE '[]'::jsonb END) x WHERE x ~ '^[0-9]{6,18}$' LIMIT 12) bc
       FROM jsonb_array_elements(p_rows) r WHERE btrim(coalesce(r->>0,''))<>'' AND btrim(coalesce(r->>1,''))<>'') z
 ON CONFLICT(code) DO UPDATE SET descr=excluded.descr,brand_name=excluded.brand_name,brand_id=excluded.brand_id,category=excluded.category,
   subcategory=excluded.subcategory,series=excluded.series,barcodes=excluded.barcodes,skey=excluded.skey,active=true,run=excluded.run,
   updated_at=CASE WHEN (t.descr,t.brand_name,t.category,t.subcategory,t.series,t.barcodes,t.active) IS DISTINCT FROM
                        (excluded.descr,excluded.brand_name,excluded.category,excluded.subcategory,excluded.series,excluded.barcodes,true) THEN now() ELSE t.updated_at END;
 GET DIAGNOSTICS n=ROW_COUNT;
 IF coalesce(p_done,false) THEN
  -- Δικλίδα: αν η φόρτωση έφερε λιγότερα από τα μισά, δεν απενεργοποιεί τίποτα.
  IF (SELECT count(*) FROM scl_private.mk_product WHERE run=p_run)*2 >= (SELECT count(*) FROM scl_private.mk_product WHERE active) THEN
   UPDATE scl_private.mk_product SET active=false,updated_at=now() WHERE active AND run<>p_run;
   GET DIAGNOSTICS off=ROW_COUNT;
  ELSE off:=-1; END IF;
 END IF;
 RETURN jsonb_build_object('rows',n,'deactivated',off,'total',(SELECT count(*) FROM scl_private.mk_product WHERE active),
  'no_brand',(SELECT count(*) FROM scl_private.mk_product WHERE active AND brand_id IS NULL));
END $function$;

CREATE OR REPLACE FUNCTION public.scl385_hq_product_missing_done(p_hq_key text, p_id uuid)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
BEGIN
 PERFORM public.scl290_assert_hq(p_hq_key);
 UPDATE scl_private.mk_product_missing SET status='done',resolved_at=now() WHERE id=p_id AND status='open';
 RETURN jsonb_build_object('ok',FOUND);
END $function$;

-- Φαρμακείο: τα προϊόντα των Brands της συμφωνίας (έως 6 Brands). Η αναζήτηση γίνεται στη σελίδα.
CREATE OR REPLACE FUNCTION public.scl385_ph_products(p_token text, p_brand_ids integer[])
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
BEGIN
 PERFORM public.scl290_token_id(p_token);
 IF p_brand_ids IS NULL OR cardinality(p_brand_ids)=0 OR cardinality(p_brand_ids)>6 THEN RETURN '[]'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_array(q.code,q.descr,q.brand_id,q.subcategory,q.series,to_jsonb(q.barcodes)) ORDER BY q.series,q.descr) FROM (
   SELECT p.* FROM scl_private.mk_product p WHERE p.active AND p.brand_id=ANY(p_brand_ids) ORDER BY p.brand_id,p.descr LIMIT 6000) q),'[]'::jsonb);
END $function$;

-- Φαρμακείο: όταν δεν βρέθηκε τίποτα στο Brand — ψάχνει σε όλο τον κατάλογο (όλες οι λέξεις, ή barcode/κωδικός).
CREATE OR REPLACE FUNCTION public.scl385_ph_product_search(p_token text, p_q text)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE raw text:=btrim(coalesce(p_q,'')); w text[];
BEGIN
 PERFORM public.scl290_token_id(p_token);
 IF length(raw)<3 OR length(raw)>60 THEN RETURN '[]'::jsonb; END IF;
 IF raw ~ '^[0-9]{5,18}$' THEN
  RETURN coalesce((SELECT jsonb_agg(jsonb_build_array(p.code,p.descr,p.brand_id,p.brand_name,p.series)) FROM scl_private.mk_product p
    WHERE p.active AND (p.code=raw OR p.barcodes @> ARRAY[raw] OR p.barcodes @> ARRAY[ltrim(raw,'0')])),'[]'::jsonb);
 END IF;
 -- Λέξεις από 6 γράμματα ψάχνονται χωρίς τα 2 τελευταία, για να πιάνουν ενικό/πληθυντικό («αντηλιακό» -> «ΑΝΤΗΛΙΑΚΑ»).
 w:=ARRAY(SELECT CASE WHEN length(x)>=6 AND x !~ '[0-9]' THEN left(x,length(x)-2) ELSE x END FROM unnest(regexp_split_to_array(scl_private.k6_norm(raw),' +')) x WHERE length(x)>=2 LIMIT 6);
 IF cardinality(w)=0 THEN RETURN '[]'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_array(q.code,q.descr,q.brand_id,q.brand_name,q.series)) FROM (
   SELECT p.* FROM scl_private.mk_product p WHERE p.active AND NOT EXISTS(SELECT 1 FROM unnest(w) x WHERE position(x IN p.skey)=0)
   ORDER BY (position(w[1] IN p.skey)=1) DESC,p.brand_name,p.descr LIMIT 20) q),'[]'::jsonb);
END $function$;

-- Φαρμακείο: καταγραφή ελεύθερου κειμένου (καλείται μετά την αποθήκευση της συμφωνίας).
CREATE OR REPLACE FUNCTION public.scl385_ph_product_missing(p_token text, p_brand_id integer, p_txt text)
 RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
DECLARE pid uuid:=public.scl290_token_id(p_token); v text:=left(regexp_replace(btrim(coalesce(p_txt,'')),'\s+',' ','g'),120);
BEGIN
 IF length(v)<2 THEN RETURN jsonb_build_object('ok',false); END IF;
 IF (SELECT count(*) FROM scl_private.mk_product_missing m WHERE m.pharmacy_id=pid AND m.created_at>now()-interval '1 day')>=100 THEN RETURN jsonb_build_object('ok',false); END IF;
 INSERT INTO scl_private.mk_product_missing(pharmacy_id,brand_id,brand_name,txt)
  VALUES(pid,(SELECT b.id FROM scl_private.mk_brand b WHERE b.id=p_brand_id),coalesce((SELECT b.name FROM scl_private.mk_brand b WHERE b.id=p_brand_id),''),v)
  ON CONFLICT(pharmacy_id,brand_name,txt) DO NOTHING;
 RETURN jsonb_build_object('ok',true);
END $function$;

REVOKE ALL ON FUNCTION public.scl385_hq_products_state(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.scl385_hq_products_load(text,text,jsonb,boolean) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.scl385_hq_product_missing_done(text,uuid) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.scl385_ph_products(text,integer[]) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.scl385_ph_product_search(text,text) FROM PUBLIC;
REVOKE ALL ON FUNCTION public.scl385_ph_product_missing(text,integer,text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.scl385_hq_products_state(text) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.scl385_hq_products_load(text,text,jsonb,boolean) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.scl385_hq_product_missing_done(text,uuid) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.scl385_ph_products(text,integer[]) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.scl385_ph_product_search(text,text) TO anon,authenticated;
GRANT EXECUTE ON FUNCTION public.scl385_ph_product_missing(text,integer,text) TO anon,authenticated;
