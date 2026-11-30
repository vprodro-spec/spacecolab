-- rollback scl385: σβήνει τα προϊόντα και τις έξι συναρτήσεις. Κανένας άλλος πίνακας δεν αγγίχτηκε.
-- Συμφωνίες που έχουν ήδη προϊόντα κρατούν κωδικό και όνομα μέσα τους (αντίγραφο της στιγμής).
DROP FUNCTION IF EXISTS public.scl385_hq_products_state(text);
DROP FUNCTION IF EXISTS public.scl385_hq_products_load(text,text,jsonb,boolean);
DROP FUNCTION IF EXISTS public.scl385_hq_product_missing_done(text,uuid);
DROP FUNCTION IF EXISTS public.scl385_ph_products(text,integer[]);
DROP FUNCTION IF EXISTS public.scl385_ph_product_search(text,text);
DROP FUNCTION IF EXISTS public.scl385_ph_product_missing(text,integer,text);
DROP TABLE IF EXISTS scl_private.mk_product_missing;
DROP TABLE IF EXISTS scl_private.mk_product;
DROP FUNCTION IF EXISTS scl_private.k6_norm(text);
