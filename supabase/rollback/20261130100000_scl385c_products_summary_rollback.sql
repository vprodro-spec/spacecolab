-- rollback scl385c: σβήνει τη σύνοψη. Η φόρτωση με ταξινομημένα barcodes μένει (είναι υπερσύνολο της προηγούμενης).
DROP FUNCTION IF EXISTS public.scl385_hq_products_summary(text);
