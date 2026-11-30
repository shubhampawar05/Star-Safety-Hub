-- =====================================================================
-- Scenario test for schema v1.1. Run on an empty database after
-- schema.sql and seed.sql:
--   psql -v ON_ERROR_STOP=1 -f tests/scenario_test.sql
-- Each "expect_fail" block must be rejected by the database; each normal
-- block must succeed. Any FAIL stops the script.
-- Data is based on the real documents (job 1015, ABC Limited, two sites).
-- =====================================================================
SET search_path = ssh, public;
\set QUIET on
SET client_min_messages = notice;

-- Runs a statement that must fail, inside a sub-transaction, with deferred checks forced now.
CREATE OR REPLACE FUNCTION pg_temp.expect_fail(p_label text, p_sql text) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  BEGIN
    SET CONSTRAINTS ALL IMMEDIATE;
    EXECUTE p_sql;
    SET CONSTRAINTS ALL DEFERRED;
    RAISE EXCEPTION 'NOT_REJECTED';
  EXCEPTION WHEN OTHERS THEN
    IF SQLERRM = 'NOT_REJECTED' THEN
      RAISE EXCEPTION 'FAIL: % was accepted but must be rejected', p_label;
    END IF;
    RAISE NOTICE 'ok   (rejected) %: %', p_label, left(SQLERRM, 110);
  END;
END $$;

-- Lookups by real keys, because rejected inserts still use up identity numbers.
CREATE OR REPLACE FUNCTION pg_temp.u(p text)  RETURNS bigint LANGUAGE sql AS $$ SELECT id FROM ssh.users WHERE login = p $$;
CREATE OR REPLACE FUNCTION pg_temp.o(p text)  RETURNS bigint LANGUAGE sql AS $$ SELECT id FROM ssh.orders WHERE order_no = p $$;
CREATE OR REPLACE FUNCTION pg_temp.ol(p text, n int) RETURNS bigint LANGUAGE sql AS $$ SELECT l.id FROM ssh.order_lines l JOIN ssh.orders o ON o.id = l.order_id WHERE o.order_no = p AND l.line_no = n $$;
CREATE OR REPLACE FUNCTION pg_temp.os(p text, n int) RETURNS bigint LANGUAGE sql AS $$ SELECT s.id FROM ssh.order_sites s JOIN ssh.orders o ON o.id = s.order_id WHERE o.order_no = p AND s.sort_order = n $$;
CREATE OR REPLACE FUNCTION pg_temp.addr(p text) RETURNS bigint LANGUAGE sql AS $$ SELECT id FROM ssh.addresses WHERE label = p $$;
CREATE OR REPLACE FUNCTION pg_temp.ok(p_label text, p_cond boolean) RETURNS void LANGUAGE plpgsql AS $$
BEGIN
  IF NOT coalesce(p_cond, false) THEN RAISE EXCEPTION 'FAIL: %', p_label; END IF;
  RAISE NOTICE 'ok   %', p_label;
END $$;

-- ---------------------------------------------------------------------
-- 1. Users, customer, plants, addresses, contact
-- ---------------------------------------------------------------------
BEGIN;
SET LOCAL app.user_id = '1';
INSERT INTO users (full_name, login, password_hash, is_admin) VALUES ('Owner', 'owner', 'hash-owner', true);
INSERT INTO users (full_name, login, password_hash, is_sales) VALUES ('Shaleen Singh', 'shaleen', 'hash-sales', true);
INSERT INTO users (full_name, login, password_hash, is_operations) VALUES ('Dispatch', 'dispatch', 'hash-ops', true);
INSERT INTO customers (name, print_name, gstin, account_handler_id, created_by)
VALUES ('ABC Limited', 'M/s ABC Limited', '29AAACA1234A1Z5', pg_temp.u('shaleen'), pg_temp.u('shaleen'));
INSERT INTO customer_plants (customer_id, code, city, state)
SELECT id, v.code, v.city, v.state FROM customers, (VALUES ('BLR','Bengaluru','Karnataka'),('KNR','Kannur','Kerala')) v(code, city, state);
INSERT INTO addresses (customer_id, label, kind, print_name, line1, city, state, pin, telephone)
SELECT c.id, v.* FROM customers c, (VALUES
 ('Head office','billing','M/s ABC Limited','Kalinga Nagar','Jajpur','Odisha','755026',NULL),
 ('Bengaluru site','delivery','M/s ABC Limited','123/749, Nagawara Main Road','Bengaluru','Karnataka','560111','+91 96200 00010'),
 ('Kannur site','delivery','M/s ABC Limited','46-777/9, Souhrudam Road','Kannur','Kerala','670113','+91 7305113123')) v;
INSERT INTO contacts (customer_id, full_name, mobile, telephone, created_by)
SELECT id, 'Ganesh N', '9620000010', '+91 22-03069500', pg_temp.u('shaleen') FROM customers;
COMMIT;
SELECT pg_temp.ok('landline kept in free format', (SELECT telephone FROM contacts WHERE full_name = 'Ganesh N') = '+91 22-03069500');
SELECT pg_temp.expect_fail('mobile with spaces (the app must normalise it first)',
  $$INSERT INTO contacts (customer_id, full_name, mobile) SELECT id, 'X', '98180 85983' FROM customers$$);
SELECT pg_temp.expect_fail('PIN that is not 6 digits',
  $$INSERT INTO addresses (customer_id, label, kind, print_name, line1, city, state, pin) SELECT id,'x','delivery','x','x','x','x','12345' FROM customers$$);

-- ---------------------------------------------------------------------
-- 2. Lead rules
-- ---------------------------------------------------------------------
INSERT INTO leads (lead_no, customer_id, account_handler_id, received_via, inquiry_date, reference_text, next_followup_date, created_by)
SELECT next_doc_number('lead'), id, pg_temp.u('shaleen'), 'mail', '2026-09-28', 'By Mail 28-09-2026', '2026-10-01', pg_temp.u('shaleen') FROM customers;
SELECT pg_temp.expect_fail('open lead without a follow-up date',
  $$INSERT INTO leads (lead_no, customer_id, account_handler_id, received_via, inquiry_date, created_by) SELECT 'L-X', id, 2, 'phone', '2026-10-01', 2 FROM customers$$);
SELECT pg_temp.expect_fail('Lost without reason and note',
  $$UPDATE leads SET stage = 'lost', lost_at = now(), stage_before_lost = 'new' WHERE lead_no = 'L-0001'$$);

-- ---------------------------------------------------------------------
-- 3. Order SO-0001 split across two sites (job sheet 1015: S300 M435 L209 XL111 2XL46 3XL9 = 1,110)
--    plus a Buy-in line of 20 helmets for Bengaluru
-- ---------------------------------------------------------------------
BEGIN;
SET LOCAL app.user_id = '3';
INSERT INTO orders (order_no, customer_id, lead_id, account_handler_id, po_ref_type, customer_po_no, po_date, received_date, dp_date, status, created_by)
SELECT next_doc_number('order'), c.id, l.id, pg_temp.u('shaleen'), 'po_number', '4500110740', '2026-07-27', '2026-07-28', '2026-08-30', 'waiting', pg_temp.u('shaleen')
  FROM customers c JOIN leads l ON l.customer_id = c.id;
INSERT INTO order_lines (order_id, line_no, description, customer_item_code, supply, style_code, unit_code, qty, rate, gst_rate, hsn, created_by) VALUES
 (pg_temp.o('SO-0001'), 1, 'Reflective Vest', '0002940000', 'make', 'vest', 'Pcs', 1110, 345, 5, '62104090', pg_temp.u('shaleen')),
 (pg_temp.o('SO-0001'), 2, 'Safety Helmet', NULL, 'buy_in', NULL, 'Nos', 20, 250, 18, NULL, pg_temp.u('shaleen'));
INSERT INTO order_line_sizes SELECT pg_temp.ol('SO-0001',1), v.s, v.q FROM (VALUES ('S',300),('M',435),('L',209),('XL',111),('2XL',46),('3XL',9)) v(s,q);
INSERT INTO order_line_sizes VALUES (pg_temp.ol('SO-0001',2), 'ONE', 20);
INSERT INTO order_sites (order_id, sort_order, delivery_address_id, address_snapshot) VALUES
 (pg_temp.o('SO-0001'), 1, pg_temp.addr('Bengaluru site'), '{"city":"Bengaluru"}'),
 (pg_temp.o('SO-0001'), 2, pg_temp.addr('Kannur site'), '{"city":"Kannur"}');
INSERT INTO order_site_allocations (order_site_id, order_line_id, order_id, qty) VALUES
 (pg_temp.os('SO-0001',1), pg_temp.ol('SO-0001',1), pg_temp.o('SO-0001'), 710),
 (pg_temp.os('SO-0001',2), pg_temp.ol('SO-0001',1), pg_temp.o('SO-0001'), 400),
 (pg_temp.os('SO-0001',1), pg_temp.ol('SO-0001',2), pg_temp.o('SO-0001'), 20);
INSERT INTO buyin_items (order_line_id) VALUES (pg_temp.ol('SO-0001',2));
SELECT queue_join(pg_temp.o('SO-0001'), pg_temp.u('shaleen'));
COMMIT;
SELECT pg_temp.ok('order saved with sizes and a two-site split', (SELECT count(*) FROM order_site_allocations) = 3);
SELECT pg_temp.ok('line value worked out (1,110 x 345 = 3,82,950)', (SELECT line_value FROM order_lines WHERE id = pg_temp.ol('SO-0001',1)) = 382950);

SELECT pg_temp.expect_fail('site quantities that do not add up to the line',
  $$UPDATE order_site_allocations SET qty = 300 WHERE order_site_id = pg_temp.os('SO-0001',2)$$);
SELECT pg_temp.expect_fail('sizes that do not add up to the line',
  $$UPDATE order_line_sizes SET qty = 400 WHERE order_line_id = pg_temp.ol('SO-0001',1) AND size_code = 'M'$$);
SELECT pg_temp.expect_fail('same customer PO entered twice',
  $$INSERT INTO orders (order_no, customer_id, account_handler_id, po_ref_type, customer_po_no, po_date, received_date, dp_date, status, not_in_queue_reason, created_by)
    SELECT 'SO-X', id, 2, 'po_number', '4500110740', '2026-07-27', '2026-07-28', '2026-08-30', 'not_in_queue', 'test', 2 FROM customers$$);
SELECT pg_temp.expect_fail('PO number type without a number',
  $$INSERT INTO orders (order_no, customer_id, account_handler_id, po_ref_type, po_date, received_date, dp_date, status, not_in_queue_reason, created_by)
    SELECT 'SO-Y', id, 2, 'po_number', '2026-07-27', '2026-07-28', '2026-08-30', 'not_in_queue', 'x', 2 FROM customers$$);
SELECT pg_temp.expect_fail('job on a Buy-in line',
  $$INSERT INTO jobs (job_no, job_date, order_id, order_line_id, stage_id, created_by) VALUES ('9999', current_date, pg_temp.o('SO-0001'), pg_temp.ol('SO-0001',2), 1, 1)$$);
SELECT pg_temp.expect_fail('allocation tying a line to a site of another order',
  $$INSERT INTO order_site_allocations (order_site_id, order_line_id, order_id, qty) VALUES (pg_temp.os('SO-0001',2), pg_temp.ol('SO-0001',2), 999, 5)$$);

-- Order SO-0002 "By Mail" (invoice SSH/26-27/2400 shows Order No: By Mail): no PO number needed
BEGIN;
INSERT INTO orders (order_no, customer_id, account_handler_id, po_ref_type, po_date, received_date, dp_date, status, not_in_queue_reason, created_by)
SELECT next_doc_number('order'), id, pg_temp.u('shaleen'), 'by_mail', '2026-11-06', '2026-11-06', '2026-11-20', 'not_in_queue', 'Logo artwork awaited', pg_temp.u('shaleen') FROM customers;
INSERT INTO order_lines (order_id, line_no, description, supply, style_code, unit_code, qty, rate, created_by)
VALUES (pg_temp.o('SO-0002'), 1, 'Reflective Jacket', 'make', 'jacket', 'Pcs', 13, 450, pg_temp.u('shaleen'));
INSERT INTO order_line_sizes VALUES (pg_temp.ol('SO-0002',1), 'L', 13);
INSERT INTO order_sites (order_id, sort_order, delivery_address_id, address_snapshot) VALUES (pg_temp.o('SO-0002'), 1, pg_temp.addr('Kannur site'), '{}');
INSERT INTO order_site_allocations (order_site_id, order_line_id, order_id, qty) VALUES (pg_temp.os('SO-0002',1), pg_temp.ol('SO-0002',1), pg_temp.o('SO-0002'), 13);
COMMIT;
SELECT pg_temp.ok('By Mail order saved without a PO number', (SELECT customer_po_no IS NULL FROM orders WHERE order_no = 'SO-0002'));

-- ---------------------------------------------------------------------
-- 4. Production queue, priority request, hold and release, start
-- ---------------------------------------------------------------------
BEGIN;
UPDATE orders SET status = 'waiting', not_in_queue_reason = NULL WHERE order_no = 'SO-0002';
SELECT queue_join(pg_temp.o('SO-0002'), pg_temp.u('shaleen'));
COMMIT;
SELECT pg_temp.ok('queue is SO-0001 then SO-0002',
  (SELECT array_agg(o.order_no ORDER BY q.position) FROM production_queue q JOIN orders o ON o.id = q.order_id) = ARRAY['SO-0001','SO-0002']);

BEGIN;
INSERT INTO approval_requests (request_type, order_id, target_table, target_id, reason, payload, requested_by)
VALUES ('priority', pg_temp.o('SO-0002'), 'orders', pg_temp.o('SO-0002'), 'Customer reminder 2', '{"wanted_position":1}', pg_temp.u('shaleen'));
UPDATE approval_requests SET status = 'approved', decided_by = pg_temp.u('owner'), decided_at = now()
 WHERE order_id = pg_temp.o('SO-0002') AND request_type = 'priority';
SELECT queue_move(pg_temp.o('SO-0002'), 1, 'priority_request', 'Customer reminder 2', pg_temp.u('shaleen'), pg_temp.u('owner'),
                  (SELECT id FROM approval_requests WHERE order_id = pg_temp.o('SO-0002') AND request_type = 'priority'));
COMMIT;
SELECT pg_temp.ok('approved priority moved SO-0002 to the top',
  (SELECT array_agg(o.order_no ORDER BY q.position) FROM production_queue q JOIN orders o ON o.id = q.order_id) = ARRAY['SO-0002','SO-0001']);
SELECT pg_temp.ok('queue change logged: who asked, who approved, old and new position',
  EXISTS (SELECT 1 FROM queue_changes WHERE order_id = pg_temp.o('SO-0002') AND change_kind = 'priority_request'
          AND old_position = 2 AND new_position = 1 AND approved_by = pg_temp.u('owner') AND requested_by = pg_temp.u('shaleen')));

SELECT pg_temp.expect_fail('second open priority request for the same order',
  $$INSERT INTO approval_requests (request_type, order_id, target_table, target_id, reason, requested_by) VALUES ('priority', pg_temp.o('SO-0001'), 'orders', 1, 'a', 2);
    INSERT INTO approval_requests (request_type, order_id, target_table, target_id, reason, requested_by) VALUES ('priority', pg_temp.o('SO-0001'), 'orders', 1, 'b', 2)$$);
SELECT pg_temp.expect_fail('hold without taking the order out of the queue',
  $$UPDATE orders SET is_on_hold = true, hold_reason_id = (SELECT id FROM list_values WHERE value = 'Payment issue'), held_at = now(), held_by = 2 WHERE order_no = 'SO-0001'$$);

BEGIN;
SELECT queue_remove(pg_temp.o('SO-0002'), 'held', 'Logo artwork awaited', pg_temp.u('owner'));
UPDATE orders SET is_on_hold = true, hold_reason_id = (SELECT id FROM list_values WHERE value = 'Logo artwork awaited'),
                  held_at = now(), held_by = pg_temp.u('owner') WHERE order_no = 'SO-0002';
COMMIT;
BEGIN;
UPDATE orders SET is_on_hold = false, hold_reason_id = NULL, held_at = NULL, held_by = NULL WHERE order_no = 'SO-0002';
SELECT queue_join(pg_temp.o('SO-0002'), pg_temp.u('owner'));
INSERT INTO queue_changes (order_id, change_kind, reason, approved_by) VALUES (pg_temp.o('SO-0002'), 'released', 'Artwork received', pg_temp.u('owner'));
COMMIT;
SELECT pg_temp.ok('released order joined the end of the queue',
  (SELECT array_agg(o.order_no ORDER BY q.position) FROM production_queue q JOIN orders o ON o.id = q.order_id) = ARRAY['SO-0001','SO-0002']);

BEGIN;
SELECT queue_remove(pg_temp.o('SO-0001'), 'started', NULL, pg_temp.u('dispatch'));
UPDATE orders SET status = 'in_production' WHERE order_no = 'SO-0001';
INSERT INTO jobs (job_no, job_date, order_id, order_line_id, stage_id, started_at, created_by)
VALUES (next_doc_number('job'), '2026-07-28', pg_temp.o('SO-0001'), pg_temp.ol('SO-0001',1), (SELECT id FROM production_stages WHERE name = 'Cutting'), now(), pg_temp.u('dispatch'));
INSERT INTO job_stage_history (job_id, from_stage_id, to_stage_id, direction, moved_by)
SELECT id, (SELECT id FROM production_stages WHERE fixed_role = 'waiting'), stage_id, 'start', pg_temp.u('dispatch') FROM jobs;
COMMIT;
SELECT pg_temp.ok('job number continues the client series (1016 after 1015)', (SELECT job_no FROM jobs) = '1016');
SELECT pg_temp.ok('queue renumbered after start: SO-0002 is now #1',
  (SELECT position FROM production_queue WHERE order_id = pg_temp.o('SO-0002')) = 1);
SELECT pg_temp.expect_fail('moving a stage back without a reason',
  $$INSERT INTO job_stage_history (job_id, from_stage_id, to_stage_id, direction, moved_by) SELECT id, 3, 2, 'back', 4 FROM jobs$$);

-- ---------------------------------------------------------------------
-- 5. Packing and dispatch to Bengaluru
-- ---------------------------------------------------------------------
BEGIN;
UPDATE jobs SET stage_id = (SELECT id FROM production_stages WHERE fixed_role = 'ready'), ready_at = now();
UPDATE buyin_items SET status = 'ready', supplier_name = 'Local dealer', received_qty = 20, received_on = current_date, ready_on = current_date;
INSERT INTO shipments (order_id, order_site_id, consignee_snapshot, status, packed_at, packed_by, created_by)
VALUES (pg_temp.o('SO-0001'), pg_temp.os('SO-0001',1), '{"to":"M/s ABC Limited, Bengaluru"}', 'packed', now(), pg_temp.u('dispatch'), pg_temp.u('dispatch'));
INSERT INTO cartons (shipment_id, carton_no, weight_kg, description)
SELECT id, v.n, v.w, v.d FROM shipments, (VALUES (1, 31.13, 'S – 300 Pcs.'), (2, 30.5, 'M – 410 Pcs.')) v(n, w, d);
INSERT INTO carton_items SELECT c.id, pg_temp.ol('SO-0001',1), v.s, v.q FROM cartons c JOIN (VALUES (1,'S',300),(2,'M',410)) v(n,s,q) ON v.n = c.carton_no;
COMMIT;
SELECT pg_temp.ok('710 vests packed for Bengaluru', (SELECT sum(qty) FROM carton_items) = 710);

SELECT pg_temp.expect_fail('packing more than the site quantity',
  $$INSERT INTO carton_items SELECT id, pg_temp.ol('SO-0001',1), 'L', 5 FROM cartons WHERE carton_no = 2$$);
UPDATE cartons SET weight_kg = 31.2 WHERE carton_no = 1;
SELECT pg_temp.ok('packing can be corrected before dispatch', (SELECT weight_kg FROM cartons WHERE carton_no = 1) = 31.2);
SELECT pg_temp.expect_fail('dispatching without invoice and GR',
  $$UPDATE shipments SET status = 'dispatched', dispatched_at = now()$$);
SELECT pg_temp.expect_fail('shipment for a site of another order',
  $$INSERT INTO shipments (order_id, order_site_id, consignee_snapshot, created_by) VALUES (pg_temp.o('SO-0002'), pg_temp.os('SO-0001',1), '{}', 4)$$);

BEGIN;
INSERT INTO invoices (invoice_no, invoice_date, grand_total, taxable_value, source) VALUES ('SSH/26-27/2400', '2026-11-25', 7316, 6200, 'busy_excel');
INSERT INTO transporters (name, tracking_type, tracking_url_template) VALUES ('Test Express', 'website', 'https://example.test/track?gr={gr_no}');
-- GR date (19-11) before the invoice date (25-11) is allowed, as on the real invoice
INSERT INTO consignments (transporter_id, gr_no, gr_date, station, freight, consignee_snapshot, original_expected_date, expected_date, created_by)
SELECT id, 'D2008579369', '2026-11-19', 'Bengaluru', 'paid', '{}', '2026-11-24', '2026-11-24', pg_temp.u('dispatch') FROM transporters WHERE name = 'Test Express';
UPDATE orders SET credit_days = 60 WHERE order_no = 'SO-0001';
UPDATE shipments SET invoice_id = (SELECT id FROM invoices WHERE invoice_no = 'SSH/26-27/2400'),
       consignment_id = (SELECT id FROM consignments WHERE gr_no = 'D2008579369'),
       status = 'dispatched', dispatched_at = now(), dispatched_by = pg_temp.u('dispatch');
COMMIT;
SELECT pg_temp.ok('invoice took the order''s 60 credit days and its customer',
  (SELECT credit_days = 60 AND customer_id IS NOT NULL FROM invoices WHERE invoice_no = 'SSH/26-27/2400'));
SELECT pg_temp.ok('GR took the Bengaluru consignee', (SELECT delivery_address_id FROM consignments WHERE gr_no = 'D2008579369') = pg_temp.addr('Bengaluru site'));
SELECT pg_temp.ok('register: Kannur 400 vests and 20 helmets still open', (SELECT sum(balance_qty) FROM v_pending_register WHERE order_no = 'SO-0001') = 420);
SELECT pg_temp.ok('shipment status view says dispatched and overdue', (SELECT status = 'dispatched' AND is_overdue FROM v_shipment_status LIMIT 1));

SELECT pg_temp.expect_fail('changing a carton after dispatch',
  $$UPDATE cartons SET weight_kg = 32 WHERE carton_no = 1$$);
SELECT pg_temp.expect_fail('adding a carton after dispatch',
  $$INSERT INTO cartons (shipment_id, carton_no, weight_kg) SELECT id, 3, 5 FROM shipments$$);
SELECT pg_temp.expect_fail('changing the consignee after dispatch',
  $$UPDATE shipments SET consignee_snapshot = '{"to":"Someone else"}'$$);
SELECT pg_temp.expect_fail('moving a dispatched shipment back to packed',
  $$UPDATE shipments SET status = 'packed'$$);
SELECT pg_temp.expect_fail('Kannur shipment added to the Bengaluru GR',
  $$INSERT INTO shipments (order_id, order_site_id, consignment_id, consignee_snapshot, created_by)
    SELECT pg_temp.o('SO-0001'), pg_temp.os('SO-0001',2), id, '{}', 4 FROM consignments WHERE gr_no = 'D2008579369'$$);
SELECT pg_temp.expect_fail('short close that takes Bengaluru below what was shipped',
  $$UPDATE order_site_allocations SET short_closed_qty = 10 WHERE order_site_id = pg_temp.os('SO-0001',1) AND order_line_id = pg_temp.ol('SO-0001',1)$$);
SELECT pg_temp.expect_fail('switching a line with a job from Make to Buy-in',
  $$UPDATE order_lines SET supply = 'buy_in' WHERE id = pg_temp.ol('SO-0001',1)$$);

-- ---------------------------------------------------------------------
-- 6. Returned shipment and re-send (FR-TRK-08)
-- ---------------------------------------------------------------------
BEGIN;
UPDATE consignments SET tracking_status = 'returned', exception_note = 'Consignee refused: site closed' WHERE gr_no = 'D2008579369';
UPDATE shipments SET status = 'returned', returned_at = now(), return_note = 'Site closed, sent back';
COMMIT;
SELECT pg_temp.ok('returned quantity is back in the balance', (SELECT sum(balance_qty) FROM v_pending_register WHERE order_no = 'SO-0001') = 1130);
BEGIN;
INSERT INTO consignments (transporter_id, gr_no, gr_date, station, freight, consignee_snapshot, original_expected_date, expected_date, created_by)
SELECT id, 'D2008579999', '2026-11-27', 'Bengaluru', 'paid', '{}', '2026-12-02', '2026-12-02', pg_temp.u('dispatch') FROM transporters WHERE name = 'Test Express';
INSERT INTO shipments (order_id, order_site_id, resend_of_id, consignee_snapshot, status, packed_at, created_by)
SELECT pg_temp.o('SO-0001'), pg_temp.os('SO-0001',1), id, '{}', 'packed', now(), pg_temp.u('dispatch') FROM shipments WHERE status = 'returned';
INSERT INTO cartons (shipment_id, carton_no, weight_kg) SELECT id, v.n, v.w FROM shipments, (VALUES (1, 31.13), (2, 30.5)) v(n, w) WHERE resend_of_id IS NOT NULL;
INSERT INTO carton_items SELECT c.id, pg_temp.ol('SO-0001',1), v.s, v.q
  FROM cartons c JOIN shipments s ON s.id = c.shipment_id AND s.resend_of_id IS NOT NULL
  JOIN (VALUES (1,'S',300),(2,'M',410)) v(n,s,q) ON v.n = c.carton_no;
UPDATE shipments SET consignment_id = (SELECT id FROM consignments WHERE gr_no = 'D2008579999'),
       invoice_id = (SELECT invoice_id FROM shipments r WHERE r.status = 'returned'),
       status = 'dispatched', dispatched_at = now()
 WHERE resend_of_id IS NOT NULL;
COMMIT;
SELECT pg_temp.ok('re-sent under a new GR with the same invoice', (SELECT count(*) FROM shipments WHERE invoice_id IS NOT NULL) = 2);
SELECT pg_temp.ok('balance back to 420 after the re-send', (SELECT sum(balance_qty) FROM v_pending_register WHERE order_no = 'SO-0001') = 420);

-- ---------------------------------------------------------------------
-- 7. Over-dispatch only with an approved request and within its extra quantity
-- ---------------------------------------------------------------------
BEGIN;
INSERT INTO approval_requests (request_type, order_id, target_table, target_id, reason, payload, requested_by, status, decided_by, decided_at)
VALUES ('over_dispatch', pg_temp.o('SO-0002'), 'order_sites', pg_temp.os('SO-0002',1), 'Customer accepts 2 extra', '{"extra_qty":2}',
        pg_temp.u('dispatch'), 'approved', pg_temp.u('owner'), now());
INSERT INTO shipments (order_id, order_site_id, consignee_snapshot, status, packed_at, allow_over_dispatch, approval_request_id, created_by)
VALUES (pg_temp.o('SO-0002'), pg_temp.os('SO-0002',1), '{}', 'packed', now(), true,
        (SELECT id FROM approval_requests WHERE request_type = 'over_dispatch'), pg_temp.u('dispatch'));
INSERT INTO cartons (shipment_id, carton_no) SELECT id, 1 FROM shipments WHERE order_id = pg_temp.o('SO-0002');
INSERT INTO carton_items SELECT c.id, pg_temp.ol('SO-0002',1), 'L', 15 FROM cartons c JOIN shipments s ON s.id = c.shipment_id WHERE s.order_id = pg_temp.o('SO-0002');
COMMIT;
SELECT pg_temp.ok('15 packed against 13 ordered with an approved extra of 2',
  (SELECT ci.qty FROM carton_items ci WHERE ci.order_line_id = pg_temp.ol('SO-0002',1)) = 15);
SELECT pg_temp.expect_fail('over-dispatch beyond the approved extra',
  $$UPDATE carton_items SET qty = 16 WHERE order_line_id = pg_temp.ol('SO-0002',1)$$);
SELECT pg_temp.expect_fail('over-dispatch flag with a request that is not approved',
  $$INSERT INTO approval_requests (request_type, order_id, target_table, target_id, reason, payload, requested_by)
      VALUES ('over_dispatch', pg_temp.o('SO-0001'), 'order_sites', 1, 'x', '{"extra_qty":5}', 4);
    INSERT INTO shipments (order_id, order_site_id, consignee_snapshot, allow_over_dispatch, approval_request_id, created_by)
      SELECT pg_temp.o('SO-0001'), pg_temp.os('SO-0001',2), '{}', true, max(id), 4 FROM approval_requests$$);

-- ---------------------------------------------------------------------
-- 8. Payments and ageing
-- ---------------------------------------------------------------------
BEGIN;
INSERT INTO receipts (customer_id, receipt_date, amount, source) SELECT id, '2026-12-10', 5000, 'manual' FROM customers;
INSERT INTO receipt_allocations SELECT r.id, i.id, 5000 FROM receipts r, invoices i WHERE i.invoice_no = 'SSH/26-27/2400';
INSERT INTO invoice_deductions (invoice_id, deduction_type, amount, source) SELECT id, 'tds', 116, 'manual' FROM invoices WHERE invoice_no = 'SSH/26-27/2400';
COMMIT;
SELECT pg_temp.ok('balance = 7,316 - 5,000 - 116 = 2,200', (SELECT balance FROM invoices WHERE invoice_no = 'SSH/26-27/2400') = 2200);
SELECT pg_temp.ok('invoice shows part paid', (SELECT pay_status FROM v_invoice_ageing WHERE invoice_no = 'SSH/26-27/2400') = 'part_paid');
SELECT pg_temp.ok('due date uses 60 credit days; the 45-day flag stays at 45',
  (SELECT due_date = date '2026-11-25' + 60 AND flag45_date = date '2026-11-25' + 45 FROM invoices WHERE invoice_no = 'SSH/26-27/2400'));
UPDATE invoices SET busy_outstanding = 1500 WHERE invoice_no = 'SSH/26-27/2400';
SELECT pg_temp.ok('Busy outstanding figure overrides the worked-out balance', (SELECT balance FROM invoices WHERE invoice_no = 'SSH/26-27/2400') = 1500);
SELECT pg_temp.expect_fail('receipt split over more than its amount',
  $$INSERT INTO invoices (invoice_no, invoice_date, grand_total, source) VALUES ('SSH/26-27/2401', current_date, 100, 'manual');
    INSERT INTO receipt_allocations SELECT r.id, i.id, 1 FROM receipts r, invoices i WHERE i.invoice_no = 'SSH/26-27/2401'$$);

-- ---------------------------------------------------------------------
-- 9. Audit, numbering, quotations
-- ---------------------------------------------------------------------
SELECT pg_temp.ok('audit log has entries', (SELECT count(*) FROM audit_log) > 30);
SELECT pg_temp.ok('passwords never reach the audit log',
  NOT EXISTS (SELECT 1 FROM audit_log WHERE new_values ? 'password_hash' OR old_values ? 'password_hash'));
SELECT pg_temp.ok('composite-key rows are audited',
  EXISTS (SELECT 1 FROM audit_log WHERE table_name = 'order_site_allocations' AND record_key LIKE '%/%'));
SELECT pg_temp.ok('update entries keep only the changed fields',
  (SELECT bool_and(NOT (new_values ? 'consignee_snapshot')) FROM audit_log WHERE table_name = 'shipments' AND action = 'update'));
SELECT pg_temp.expect_fail('editing the audit log', $$UPDATE audit_log SET user_id = 0$$);
SELECT pg_temp.expect_fail('deleting from the audit log', $$DELETE FROM audit_log$$);
SELECT pg_temp.expect_fail('emptying the audit log', $$TRUNCATE audit_log$$);
SELECT pg_temp.expect_fail('setting a number series below a number already issued',
  $$UPDATE number_series SET next_number = 1000 WHERE code = 'job'$$);
SELECT pg_temp.expect_fail('quotation marked Sent without a date',
  $$INSERT INTO quotations (base_number, lead_id, customer_id, quote_date, account_handler_id, status, valid_until, created_by)
    SELECT '3201', l.id, l.customer_id, '2026-10-03', 2, 'sent', '2027-01-01', 2 FROM leads l$$);
SELECT pg_temp.ok('edited rows got a new version number', (SELECT max(version) FROM shipments) > 1);

-- ---------------------------------------------------------------------
-- 10. Rules added after the scenario review (v1.2)
-- ---------------------------------------------------------------------
SELECT pg_temp.expect_fail('DP before the PO date (R-05)',
  $$UPDATE orders SET dp_date = '2026-07-01' WHERE order_no = 'SO-0001'$$);
SELECT pg_temp.expect_fail('sample sent by courier without a docket (R-04)',
  $$INSERT INTO sample_sheets (base_number, lead_id, customer_id, sheet_date, status, sent_on, sent_via, created_by)
    SELECT '0229', l.id, l.customer_id, current_date, 'sent', current_date, 'courier', 2 FROM leads l$$);
SELECT pg_temp.expect_fail('switching off the last active Admin (R-02)',
  $$UPDATE users SET is_active = false WHERE login = 'owner'$$);
SELECT pg_temp.expect_fail('delivery site using another customer''s address',
  $$INSERT INTO customers (name, print_name, account_handler_id, created_by) VALUES ('Other Ltd', 'M/s Other Ltd', 2, 2);
    INSERT INTO addresses (customer_id, label, kind, print_name, line1, city, state, pin)
      SELECT id, 'Other site', 'delivery', 'M/s Other Ltd', 'x', 'Delhi', 'Delhi', '110001' FROM customers WHERE name = 'Other Ltd';
    INSERT INTO order_sites (order_id, sort_order, delivery_address_id, address_snapshot)
      VALUES (pg_temp.o('SO-0001'), 9, pg_temp.addr('Other site'), '{}')$$);
SELECT pg_temp.expect_fail('same GR number typed with different spacing and case',
  $$INSERT INTO consignments (transporter_id, gr_no, gr_date, station, freight, consignee_snapshot, original_expected_date, expected_date, created_by)
    SELECT id, ' d2008579999 ', '2026-11-27', 'Bengaluru', 'paid', '{}', '2026-12-02', '2026-12-02', 4 FROM transporters WHERE name = 'Test Express'$$);

-- Sizes to follow (R-14): total now, sizes later
BEGIN;
INSERT INTO orders (order_no, customer_id, account_handler_id, po_ref_type, customer_po_no, po_date, received_date, dp_date, status, not_in_queue_reason, created_by)
SELECT next_doc_number('order'), id, pg_temp.u('shaleen'), 'po_number', 'PO-SIZES-LATER', '2026-11-28', '2026-11-28', '2026-12-28', 'not_in_queue', 'Sizes to follow', pg_temp.u('shaleen') FROM customers WHERE name = 'ABC Limited';
INSERT INTO order_lines (order_id, line_no, description, supply, style_code, unit_code, qty, rate, sizes_pending, po_unit_note, created_by)
VALUES (pg_temp.o('SO-0003'), 1, 'Reflective Vest', 'make', 'vest', 'Pcs', 120, 345, true, 'PO in dozens: 10 dz', pg_temp.u('shaleen'));
INSERT INTO order_sites (order_id, sort_order, delivery_address_id, address_snapshot) VALUES (pg_temp.o('SO-0003'), 1, pg_temp.addr('Kannur site'), '{}');
INSERT INTO order_site_allocations (order_site_id, order_line_id, order_id, qty) VALUES (pg_temp.os('SO-0003',1), pg_temp.ol('SO-0003',1), pg_temp.o('SO-0003'), 120);
COMMIT;
SELECT pg_temp.ok('order saved with sizes to follow', (SELECT sizes_pending FROM order_lines WHERE id = pg_temp.ol('SO-0003',1)));
SELECT pg_temp.expect_fail('clearing sizes-to-follow before the sizes add up',
  $$UPDATE order_lines SET sizes_pending = false WHERE id = pg_temp.ol('SO-0003',1)$$);

-- Hold blocks packing (R-16)
BEGIN;
UPDATE orders SET is_on_hold = true, hold_reason_id = (SELECT id FROM list_values WHERE value = 'Payment issue'), held_at = now(), held_by = pg_temp.u('owner') WHERE order_no = 'SO-0003';
COMMIT;
SELECT pg_temp.expect_fail('packing an order that is on hold (R-16)',
  $$INSERT INTO shipments (order_id, order_site_id, consignee_snapshot, status, packed_at, created_by)
    VALUES (pg_temp.o('SO-0003'), pg_temp.os('SO-0003',1), '{}', 'packed', now(), 4)$$);

-- Lost consignment: quantity back in the balance, re-sent (SC-TRK-10)
BEGIN;
UPDATE consignments SET tracking_status = 'lost', exception_note = 'Transporter reports lost' WHERE gr_no = 'D2008579999';
UPDATE shipments SET status = 'lost', returned_at = now(), return_note = 'Lost in transit' WHERE consignment_id = (SELECT id FROM consignments WHERE gr_no = 'D2008579999');
COMMIT;
SELECT pg_temp.ok('lost quantity is back in the balance', (SELECT sum(balance_qty) FROM v_pending_register WHERE order_no = 'SO-0001') = 1130);
BEGIN;
INSERT INTO shipments (order_id, order_site_id, consignee_snapshot, status, packed_at, created_by)
VALUES (pg_temp.o('SO-0001'), pg_temp.os('SO-0001',1), '{}', 'packed', now(), pg_temp.u('dispatch'));
INSERT INTO cartons (shipment_id, carton_no, weight_kg) SELECT max(id), 1, 30 FROM shipments;
INSERT INTO carton_items SELECT max(c.id), pg_temp.ol('SO-0001',1), 'S', 300 FROM cartons c;
COMMIT;
SELECT pg_temp.ok('lost goods packed again for re-send', (SELECT count(*) FROM shipments WHERE status = 'packed' AND order_id = pg_temp.o('SO-0001')) = 1);

-- Credit note and customer-reported delivery
INSERT INTO invoice_deductions (invoice_id, deduction_type, amount, reference, source)
SELECT id, 'credit_note', 100, 'CN/26-27/012', 'busy_excel' FROM invoices WHERE invoice_no = 'SSH/26-27/2400';
SELECT pg_temp.ok('credit note recorded as a deduction', (SELECT deduction_total FROM invoices WHERE invoice_no = 'SSH/26-27/2400') = 216);
INSERT INTO tracking_events (consignment_id, event_at, status, source, created_by)
SELECT id, now(), 'delivered', 'customer', pg_temp.u('dispatch') FROM consignments WHERE gr_no = 'D2008579369';
SELECT pg_temp.ok('delivery reported by the customer is accepted', EXISTS (SELECT 1 FROM tracking_events WHERE source = 'customer'));
INSERT INTO consignments (transporter_id, gr_no, gr_date, station, freight, consignee_snapshot, original_expected_date, expected_date,
                          tracking_status, exception_note, created_by)
SELECT id, 'UNDEL-1', current_date, 'Kannur', 'paid', '{}', current_date + 5, current_date + 5, 'undelivered', 'Gate closed', pg_temp.u('dispatch')
  FROM transporters WHERE name = 'Test Express';
SELECT pg_temp.ok('undelivered GRs are on the overdue list even before their date',
  EXISTS (SELECT 1 FROM v_overdue_consignments WHERE gr_no = 'UNDEL-1'));

\echo 'All scenario checks passed.'
