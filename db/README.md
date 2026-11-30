# Database (PostgreSQL 16)

Schema v1.3 for the Star Safety Hub lead-to-payment system, built from PRD v2 (30 Nov 2026). Requirement IDs from the PRD (FR-xx, BR-xx, NFR-xx) are noted next to each table in `schema.sql`.

| File | What it is |
| --- | --- |
| `schema.sql` | 77 tables, 7 views, integrity triggers, queue functions, audit log. Everything lives in schema `ssh`. |
| `seed.sql` | Starting data taken from the client's documents: sizes, units, styles and spec fields, placeholder production stages, lists, number series (sample 0229, TDS A-338, quotation 3201, job 1016), company details, 14 fabrics, 10 products, transporters, the vest size chart. No customers, people or bank details. |
| `tests/scenario_test.sql` | 73 checks that push real cases through the database (split order, sizes to follow, priority request, hold, packing locked after dispatch, part and over-dispatch, returned and lost shipments re-sent, payments, credit notes, audit). Every rule that must reject bad data is tested. |

## Run it

```bash
docker run -d --name ssh-pg -e POSTGRES_PASSWORD=dev -e POSTGRES_DB=ssh -p 5432:5432 postgres:16
```

```bash
psql -h localhost -U postgres -d ssh -v ON_ERROR_STOP=1 -f schema.sql -f seed.sql -f tests/scenario_test.sql
```

The last line of output must be `All scenario checks passed.` Run the test only on an empty database.

## Rules the app must follow

- **User for the audit log.** Start every write transaction with `SET LOCAL app.user_id = '<user id>';`. Background jobs (Busy sync, status refresh) also set `SET LOCAL app.system = 'on'` so they do not bump `version`.
- **Optimistic locking (FR-SYS-04).** Every editable record has `version`. Save with `... WHERE id = $1 AND version = $2`. When a form saves child rows (sizes, site quantities, cartons), also run `UPDATE orders SET version = version WHERE id = $1 AND version = $2`; 0 rows means someone else changed it.
- **Numbers.** Always take document numbers from `next_doc_number('<series>')`. It locks the series until commit, so do not render PDFs inside that transaction.
- **Production queue.** Change it only through `queue_join`, `queue_move` and `queue_remove`. They lock the queue, renumber 1..N and write `queue_changes`. A waiting, not-held order must be in the queue, and no other order may be. This is checked at commit.
- **Orders.** For each line, sizes must add up to the line quantity and site quantities must add up to the line quantity. A site's size split is optional. Insert all of an order's rows in one transaction; the checks run at commit.
- **Mobile numbers.** Strip spaces, dashes, `+91` and a leading 0 before saving (10 digits). Landline and telephone fields are free text.
- **Statuses.** Order and site statuses are set by the app from jobs, buy-in lines, shipments and invoices (PRD section 6). Paid / part paid / overdue / over 45 days are never stored: read them from `v_invoice_ageing`. The one shipment status a screen shows comes from `v_shipment_status`.
- **Packing, then dispatch.** Save packing as status `packed` (cartons, address, envelope name, notes; optional packing documents in `documents` with type "Packing document"). It can be edited while `packing` or `packed`. Dispatch is a separate action that sets invoice, GR and `dispatched`. After that the database rejects any change to the packing details or cartons, and the shipment cannot go back to packed.
- **Returned shipments (FR-TRK-08).** Mark the shipment `returned` with a note. Its quantity goes back to the balance. Re-send it as a new shipment with `resend_of_id`, under a new GR; the same invoice may be used again.
- **Deletes.** Never `DELETE` business rows from the app. Set `deleted_at` / `deleted_by` after an approved delete request.
- **Production roles.** Run the app as a role that owns nothing, and `REVOKE UPDATE, DELETE, TRUNCATE ON ssh.audit_log` from it. The schema owner is a separate role, used only for migrations.

## Design choices

- **Garment specs are `jsonb`,** because Admin can add spec fields per style. Anything that is added up or checked (sizes, site quantities, cartons) is a normal row.
- **One shipment is one invoice for one delivery site.** One consignment (GR) carries one or more shipments to the same consignee and is tracked as one unit.
- **Short-closed, cancelled and shipped-before-go-live quantities** are kept per site (`order_site_allocations`), because balances are per site.
- **Working assumptions are data, not code** (PRD section 11): production stages, number starts, HSN/GST per product, transporter tracking type, size label per print. A later answer changes a row, not the schema.
