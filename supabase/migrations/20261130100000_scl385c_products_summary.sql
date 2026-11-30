-- scl385c · Κ6α · δύο μικρές προσθήκες πάνω στο scl385 (ο πίνακας προϊόντων είναι ακόμα άδειος).
-- 1) Ελαφριά σύνοψη για την καρτέλα «Προϊόντα» των Κεντρικών (χωρίς τις 47.000 γραμμές).
-- 2) Η φόρτωση αποθηκεύει τα barcodes ταξινομημένα, ώστε ο έλεγχος «τι αλλάζει» πριν τη φόρτωση να είναι ακριβής.
CREATE OR REPLACE FUNCTION public.scl385_hq_products_summary(p_hq_key text)
 RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path TO ''
AS $function$
BEGIN
 PERFORM public.scl290_assert_hq(p_hq_key);
 RETURN jsonb_build_object(
  'total',(SELECT count(*) FROM scl_private.mk_product WHERE active),
  'inactive',(SELECT count(*) FROM scl_private.mk_product WHERE NOT active),
  'no_brand',(SELECT count(*) FROM scl_private.mk_product WHERE active AND brand_id IS NULL),
  'brands',(SELECT count(DISTINCT brand_id) FROM scl_private.mk_product WHERE active AND brand_id IS NOT NULL),
  'updated_at',(SELECT max(updated_at) FROM scl_private.mk_product),
  'missing',(SELECT coalesce(jsonb_agg(jsonb_build_object('id',m.id,'brand',m.brand_name,'txt',m.txt,'at',m.created_at,'pharmacy',g.name) ORDER BY m.created_at DESC),'[]'::jsonb)
     FROM scl_private.mk_product_missing m LEFT JOIN public.scl290_registry g ON g.pharmacy_id=m.pharmacy_id WHERE m.status='open'));
END $function$;
REVOKE ALL ON FUNCTION public.scl385_hq_products_summary(text) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.scl385_hq_products_summary(text) TO anon,authenticated;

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
         ARRAY(SELECT y.x FROM (SELECT DISTINCT x FROM jsonb_array_elements_text(CASE WHEN jsonb_typeof(r->6)='array' THEN r->6 ELSE '[]'::jsonb END) x WHERE x ~ '^[0-9]{6,18}$') y ORDER BY y.x COLLATE "C" LIMIT 12) bc
       FROM jsonb_array_elements(p_rows) r WHERE btrim(coalesce(r->>0,''))<>'' AND btrim(coalesce(r->>1,''))<>'') z
 ON CONFLICT(code) DO UPDATE SET descr=excluded.descr,brand_name=excluded.brand_name,brand_id=excluded.brand_id,category=excluded.category,
   subcategory=excluded.subcategory,series=excluded.series,barcodes=excluded.barcodes,skey=excluded.skey,active=true,run=excluded.run,
   updated_at=CASE WHEN (t.descr,t.brand_name,t.category,t.subcategory,t.series,t.barcodes,t.active) IS DISTINCT FROM
                        (excluded.descr,excluded.brand_name,excluded.category,excluded.subcategory,excluded.series,excluded.barcodes,true) THEN now() ELSE t.updated_at END;
 GET DIAGNOSTICS n=ROW_COUNT;
 IF coalesce(p_done,false) THEN
  IF (SELECT count(*) FROM scl_private.mk_product WHERE run=p_run)*2 >= (SELECT count(*) FROM scl_private.mk_product WHERE active) THEN
   UPDATE scl_private.mk_product SET active=false,updated_at=now() WHERE active AND run<>p_run;
   GET DIAGNOSTICS off=ROW_COUNT;
  ELSE off:=-1; END IF;
 END IF;
 RETURN jsonb_build_object('rows',n,'deactivated',off,'total',(SELECT count(*) FROM scl_private.mk_product WHERE active),
  'no_brand',(SELECT count(*) FROM scl_private.mk_product WHERE active AND brand_id IS NULL));
END $function$;
