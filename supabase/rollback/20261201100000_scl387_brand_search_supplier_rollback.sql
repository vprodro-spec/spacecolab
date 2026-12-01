-- Επαναφορά scl387: η αναζήτηση Brand όπως ήταν (μόνο με το όνομα του Brand).
CREATE OR REPLACE FUNCTION public.scl380_ph_brand_search(p_token text, p_q text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE q text:=btrim(coalesce(p_q,''));
BEGIN
 PERFORM public.scl290_token_id(p_token);
 IF length(q)<2 OR length(q)>60 THEN RETURN '[]'::jsonb; END IF;
 RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id',y.id,'name',y.name,'code',y.code,'scopes',scl_private.mk_brand_scopes(y.id,false),
    'suppliers',y.sup,'supplier',CASE WHEN jsonb_array_length(y.sup)=1 THEN y.sup->0 END) ORDER BY y.rn) FROM (
  SELECT b.id,b.name,b.code,
    coalesce((SELECT jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'code',c.code,'test',c.is_test) ORDER BY c.is_test,s.w DESC,c.name)
      FROM (SELECT z.company_id,max(z.w) w FROM (SELECT cb.company_id,1000000 w FROM scl_private.mk_company_brand cb WHERE cb.brand_id=b.id
            UNION ALL SELECT bs.company_id,bs.items FROM scl_private.mk_brand_supplier bs WHERE bs.brand_id=b.id) z GROUP BY z.company_id) s
      JOIN scl_private.mk_company c ON c.id=s.company_id),'[]'::jsonb) sup,
   row_number() OVER(ORDER BY (upper(b.name) LIKE upper(q)||'%') DESC, b.pharmacies DESC, b.name) rn
  FROM scl_private.mk_brand b WHERE position(upper(q) IN upper(b.name))>0 ORDER BY rn LIMIT 12) y),'[]'::jsonb);
END $function$;
